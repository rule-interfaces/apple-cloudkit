#if Sync && canImport(CloudKit)
    public import Apple_CloudKit
    public import Sync

    extension Apple.CloudKit.Engine {
        nonisolated public var sharing: Sync.Sharing {
            Sync.Sharing(
                share: { input throws(Sync.Sharing.Refusal) in
                    let access = input.access
                    let shared = try await self.share(input.root) { $0.publicPermission = access == .write ? .readWrite : .readOnly }
                    guard let invitation = shared.invitation else { throw .unavailable(Sync.Unavailable(reason: "the share has no address")) }
                    return invitation
                },
                accept: { input throws(Sync.Sharing.Refusal) in
                    guard let url = input.invitation.url else { throw .invitation }
                    return try await self.accept(self.metadata(url))
                },
                end: { input throws(Sync.Sharing.Refusal) in try await self.end(input.root) }
            )
        }

        private func run() throws(Sync.Sharing.Refusal) {
            guard status.isRunning else { throw .unavailable(Sync.Unavailable(reason: "the engine does not run")) }
        }

        private func asked<Value>(_ body: () async throws(Apple.CloudKit.Failure) -> Value) async throws(Sync.Sharing.Refusal) -> Value {
            do throws(Apple.CloudKit.Failure) {
                return try await body()
            } catch {
                throw .unavailable(Sync.Unavailable(reason: "\(error)"))
            }
        }

        private func apply(_ batch: Sync.Batch) async throws(Sync.Sharing.Refusal) {
            do throws(Sync.Unavailable) {
                try await store.apply(batch)
            } catch {
                throw .unavailable(error)
            }
            signal()
        }

        private func found(_ id: CKRecord.ID) async throws(Sync.Sharing.Refusal) -> CKRecord? {
            do throws(Apple.CloudKit.Failure) {
                return try await cloud.database(holding: id.zoneID).records.find(id)
            } catch {
                if error.code == .unknownItem || error.code == .zoneNotFound { return nil }
                throw .unavailable(Sync.Unavailable(reason: "\(error)"))
            }
        }
    }

    extension Apple.CloudKit.Engine {
        private static let attempts = 3

        public func share(
            _ root: Sync.Record.ID,
            configure: @Sendable (CKShare) -> Void = { _ in }
        ) async throws(Sync.Sharing.Refusal) -> Apple.CloudKit.Share.Invitation {
            try run()
            let rules = coding.rules
            if let kind = root.name.kind, rules.parents[kind] != nil || rules.privates.contains(kind) { throw rules.privates.contains(kind) ? .kept : .child }
            guard root.zone.owner == .current else { throw .foreign }
            for attempt in 1...Self.attempts {
                guard let record = try await found(root.native) else { throw .unsent }
                let share = try await share(of: record) ?? CKShare(rootRecord: record, shareID: root.share)
                configure(share)
                let outcome = try await asked { () throws(Apple.CloudKit.Failure) in
                    try await cloud.private.records.modify(saving: [share, record], deleting: [], policy: .ifServerRecordUnchanged, atomically: true)
                }
                let results = [outcome.saved[share.recordID], outcome.saved[record.recordID]]
                let isChanged = results.contains { if case .failure(let failure)? = $0 { failure.code == .serverRecordChanged } else { false } }
                if isChanged, attempt < Self.attempts { continue }
                let (saved, above) = try await asked { () throws(Apple.CloudKit.Failure) in
                    (try outcome.saved(share.recordID), try outcome.saved(record.recordID))
                }
                guard let share = saved as? CKShare, let shared = await self.share(share) else { throw .unshared }
                try await apply(Sync.Batch(changes: coding.record(above).map { [.save($0)] } ?? [], shares: [shared]))
                return Apple.CloudKit.Share.Invitation(container: container, share: share)
            }
            throw .unavailable(Sync.Unavailable(reason: "the record keeps changing"))
        }

        private func share(of record: CKRecord) async throws(Sync.Sharing.Refusal) -> CKShare? {
            guard let id = record.share?.recordID else { return nil }
            return try await found(id) as? CKShare
        }

        private func metadata(_ url: URL) async throws(Sync.Sharing.Refusal) -> Apple.CloudKit.Share.Metadata {
            do throws(Apple.CloudKit.Failure) {
                return try await cloud.shares.metadata(.url(url), withRoot: true)
            } catch {
                if error.code == .unknownItem { throw .invitation }
                throw .unavailable(Sync.Unavailable(reason: "\(error)"))
            }
        }

        @discardableResult
        public func accept(_ metadata: Apple.CloudKit.Share.Metadata) async throws(Sync.Sharing.Refusal) -> Sync.Share {
            try run()
            guard metadata.container == container, let root = metadata.root else { throw .invitation }
            let accepted = try await asked { () throws(Apple.CloudKit.Failure) in try await cloud.shares.accept(metadata) }
            let id = Sync.Record.ID(root)
            let share = accepted.share(of: id)
            try await apply(Sync.Batch(shares: [share]))
            try await asked { () throws(Apple.CloudKit.Failure) in try await transports[id.scope]?.fetch([root.zoneID]) }
            return share
        }

        func end(_ root: Sync.Record.ID) async throws(Sync.Sharing.Refusal) {
            try run()
            guard let record = try await found(root.native), let share = record.share?.recordID, try await found(share) != nil else { throw .unshared }
            try await asked { () throws(Apple.CloudKit.Failure) in try await cloud.database(holding: share.zoneID).records.delete(share) }
            var changes = [Sync.Change.leave(root)]
            if root.zone.owner == .current, let record = try await found(root.native).flatMap({ coding.record($0) }) { changes.append(.save(record)) }
            try await apply(Sync.Batch(changes: changes))
        }
    }
#endif
