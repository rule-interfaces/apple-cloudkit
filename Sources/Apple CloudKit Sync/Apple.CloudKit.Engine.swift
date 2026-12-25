#if Sync && canImport(CloudKit)
    public import Apple_CloudKit
    package import Cardinal
    import Clock_Concurrency
    public import Sync
    public import Throttle
    #if canImport(UIKit) && os(iOS)
        public import UIKit
    #endif

    extension Apple.CloudKit {
        public actor Engine {
            nonisolated public let container: String

            nonisolated let cloud: Apple.CloudKit

            nonisolated let store: Sync.Store

            nonisolated let coding: Coding

            nonisolated let leaving: Sync.Account.Rows

            nonisolated private let edits: @Sendable () -> AsyncStream<Void>

            nonisolated private let open: @Sendable (CKDatabase.Scope, Data?, Engine) throws(Apple.CloudKit.Failure) -> any Transport

            public internal(set) var status = Status() {
                didSet { for listener in listeners.values { listener.yield(status) } }
            }

            private var listeners: [Int: AsyncStream<Status>.Continuation] = [:]

            private var count = 0

            package private(set) var transports: [CKDatabase.Scope: any Transport] = [:]

            private var signals: Task<Void, Never>?

            private var position = Position()

            private var kept = Position()

            private var isKeeping = false

            private var lines: [CKDatabase.Scope: Line] = [:]

            private var roots: [CKRecord.ID: Sync.Record.ID] = [:]

            private var account: (change: Event.Account, scope: CKDatabase.Scope, task: Task<Void, Never>)?

            package init(
                container: String,
                cloud: Apple.CloudKit,
                store: Sync.Store,
                rules: Sync.Rules,
                leaving: Sync.Account.Rows,
                assets: Assets = Assets(),
                edits: @escaping @Sendable () -> AsyncStream<Void>,
                open: @escaping @Sendable (CKDatabase.Scope, Data?, Engine) throws(Apple.CloudKit.Failure) -> any Transport
            ) {
                self.container = container
                self.cloud = cloud
                self.store = store
                self.coding = Coding(rules: rules, assets: assets)
                self.leaving = leaving
                self.edits = edits
                self.open = open
            }
        }
    }

    extension Apple.CloudKit.Engine {
        package static let retries: Cardinal = 5

        public init(
            _ container: CKContainer,
            store: Sync.Store,
            rules: Sync.Rules,
            leaving: Sync.Account.Rows = .removed,
            edits: @escaping @Sendable () -> AsyncStream<Void>
        ) throws(Throttle.Error) {
            self.init(
                container: container.containerIdentifier ?? "",
                cloud: .container(container).retrying(
                    limit: Self.retries,
                    backoff: try Throttle.Backoff(first: .seconds(1), ceiling: .seconds(60)),
                    clock: ContinuousClock()
                ),
                store: store,
                rules: rules,
                leaving: leaving,
                edits: edits,
                open: { scope, state, engine throws(Apple.CloudKit.Failure) in try Native(container.database(with: scope), state: state, for: engine) }
            )
        }

        nonisolated var home: CKRecordZone { CKRecordZone(zoneID: coding.rules.home.native) }

        public var statuses: AsyncStream<Status> {
            let (stream, listener) = AsyncStream.makeStream(of: Status.self, bufferingPolicy: .bufferingNewest(1))
            count += 1
            let number = count
            listeners[number] = listener
            listener.onTermination = { [weak self] _ in Task { await self?.forget(number) } }
            listener.yield(status)
            return stream
        }

        private func forget(_ listener: Int) { listeners[listener] = nil }

        package func surface(_ failure: Apple.CloudKit.Failure) { status.failure = failure }

        nonisolated func asking<Value>(_ body: () async throws(Sync.Unavailable) -> Value) async throws(Apple.CloudKit.Failure) -> Value {
            do throws(Sync.Unavailable) {
                return try await body()
            } catch {
                throw .system(error)
            }
        }

        nonisolated func writing(_ body: @escaping @Sendable () async throws(Sync.Unavailable) -> Void) async throws(Apple.CloudKit.Failure) {
            let result = await Task { () -> Result<Void, Sync.Unavailable> in
                do throws(Sync.Unavailable) {
                    return .success(try await body())
                } catch {
                    return .failure(error)
                }
            }.value
            do throws(Sync.Unavailable) {
                try result.get()
            } catch {
                throw .system(error)
            }
        }
    }

    extension Apple.CloudKit.Engine {
        public func start() async throws(Apple.CloudKit.Failure) {
            guard !status.isRunning else { return }
            status.isRunning = true
            do throws(Apple.CloudKit.Failure) {
                position = try Position(try await asking { () throws(Sync.Unavailable) in try await store.position() })
                kept = position
                guard status.isRunning else { return }
                lines = [.private: Line(), .shared: Line()]
                for scope in lines.keys { transports[scope] = try open(scope, position[scope], self) }
            } catch {
                transports = [:]
                status.isRunning = false
                throw error
            }
            signals = Task { [weak self, edits] in
                for await _ in edits() { await self?.signal() }
            }
            do throws(Apple.CloudKit.Failure) {
                guard try await cloud.account.status() == .available else { return }
            } catch {
                return surface(error)
            }
            transports[.private]?.save(home)
            signal()
        }

        public func stop() async {
            signals?.cancel()
            signals = nil
            let stopped = transports
            transports = [:]
            lines = [:]
            roots = [:]
            status.isRunning = false
            status.isFetching = false
            status.isSending = false
            for transport in stopped.values { await transport.cancel() }
        }

        package func signal() {
            for (scope, transport) in transports {
                lines[scope]?.fruitless = 0
                lines[scope]?.signals += 1
                transport.pend(lines[scope]?.tracked ?? [], isUntracked: true)
            }
        }
    }

    extension Apple.CloudKit.Engine {
        public func fetch() async throws(Apple.CloudKit.Failure) {
            for scope in [CKDatabase.Scope.private, .shared] { try await transports[scope]?.fetch(nil) }
        }

        public func send() async throws(Apple.CloudKit.Failure) {
            signal()
            for scope in [CKDatabase.Scope.private, .shared] {
                for _ in 0..<Line.rounds {
                    try await transports[scope]?.send()
                    guard lines[scope]?.isAgain == true else { break }
                }
            }
        }

        public func sync() async throws(Apple.CloudKit.Failure) {
            try await fetch()
            try await send()
        }

        @MainActor public func send(
            on notification: Notification.Name,
            of center: NotificationCenter = .default,
            during begin: @MainActor () -> @MainActor () -> Void = { {} }
        ) async {
            for await _ in center.notifications(named: notification).map({ _ in () }) {
                let end = begin()
                do throws(Apple.CloudKit.Failure) {
                    try await send()
                } catch {
                    await surface(error)
                }
                end()
            }
        }
    }

    extension Apple.CloudKit.Engine {
        package func receive(_ event: Event, from scope: CKDatabase.Scope) async {
            guard transports[scope] != nil else { return }
            await drain(scope)
            switch event {
            case .account(let change): await become(change, from: scope)
            case .begins(let activity): note(activity, 1, scope)
            case .ends(let activity): note(activity, -1, scope)
            case .fetched(let records, let deleted): await take(records, deleted: deleted, from: scope)
            case .lost(let zones): await lose(zones, from: scope)
            case .sent(let sent): await settle(sent, in: scope)

            case .state(let state):
                position[scope] = state
                await keep()
            }
        }

        private func note(_ activity: Event.Activity, _ change: Int, _ scope: CKDatabase.Scope) {
            lines[scope]?.activities[activity, default: 0] += change
            if activity == .sending, change > 0 {
                lines[scope]?.offered = [:]
                lines[scope]?.flight = [:]
                lines[scope]?.tracked = []
                lines[scope]?.isAgain = false
                lines[scope]?.hasSaved = false
            } else if activity == .sending, let line = lines[scope] {
                lines[scope]?.fruitless = line.hasSaved ? 0 : line.fruitless + 1
                transports[scope]?.pend(line.tracked, isUntracked: line.isAgain && line.fruitless < Line.rounds)
            }
            status.isFetching = lines.values.contains { $0.activities[.fetching, default: 0] > 0 }
            status.isSending = lines.values.contains { $0.activities[.sending, default: 0] > 0 }
        }

        private func keep() async {
            guard !isKeeping else { return }
            isKeeping = true
            defer { isKeeping = false }
            while true {
                var latest = position
                for (scope, line) in lines where !line.unapplied.isEmpty { latest[scope] = kept[scope] }
                guard kept != latest else { return }
                do throws(Apple.CloudKit.Failure) {
                    let position = try latest.position()
                    try await writing { [store] () throws(Sync.Unavailable) in try await store.apply(Sync.Batch(position: position)) }
                } catch {
                    return surface(error)
                }
                kept = latest
            }
        }

        private func apply(_ batch: Sync.Batch, from scope: CKDatabase.Scope) async {
            lines[scope]?.unapplied.append(batch)
            await drain(scope)
        }

        private func drain(_ scope: CKDatabase.Scope) async {
            guard lines[scope]?.unapplied.isEmpty == false else { return }
            while let batch = lines[scope]?.unapplied.first {
                do throws(Apple.CloudKit.Failure) {
                    try await writing { [store] () throws(Sync.Unavailable) in try await store.apply(batch) }
                } catch {
                    return surface(error)
                }
                if lines[scope]?.unapplied.isEmpty == false { lines[scope]?.unapplied.removeFirst() }
            }
            await keep()
            signal()
        }
    }

    extension Apple.CloudKit.Engine {
        private func become(_ change: Event.Account, from scope: CKDatabase.Scope) async {
            if let last = account, last.change == change, last.scope != scope {
                account = nil
                return await last.task.value
            }
            let task = Task { await become(change) }
            account = (change, scope, task)
            await task.value
        }

        private func become(_ change: Event.Account) async {
            do throws(Apple.CloudKit.Failure) {
                switch change {
                case .signedIn: try await signIn()
                case .signedOut: try await leave()

                case .switched:
                    try await leave()
                    try await signIn()
                }
            } catch {
                surface(error)
            }
        }

        private func leave() async throws(Apple.CloudKit.Failure) {
            position = Position()
            kept = Position()
            roots = [:]
            for scope in lines.keys { lines[scope] = Line() }
            let rows = leaving
            try await writing { [store] () throws(Sync.Unavailable) in try await store.account(.left(rows)) }
        }

        private func signIn() async throws(Apple.CloudKit.Failure) {
            transports[.private]?.save(home)
            try await writing { [store] () throws(Sync.Unavailable) in try await store.account(.signedIn) }
            signal()
        }
    }

    extension Apple.CloudKit.Engine {
        package func batch(
            for scope: CKDatabase.Scope,
            within isWanted: @Sendable (CKSyncEngine.PendingRecordZoneChange) -> Bool = { _ in true }
        ) async -> CKSyncEngine.RecordZoneChangeBatch? {
            let signals = lines[scope]?.signals
            let line: [Sync.Pending]
            do throws(Apple.CloudKit.Failure) {
                line = try await next(in: scope, within: isWanted)
            } catch {
                surface(error)
                return nil
            }
            var (records, changes, pendings): ([CKRecord.ID: CKRecord], [CKSyncEngine.PendingRecordZoneChange], [CKRecord.ID: Sync.Pending]) = ([:], [], [:])
            for pending in line where changes.count + 1 < Line.limit {
                let change = pending.change.native
                guard let id = change.id, pendings[id] == nil else { continue }
                if case .save(let record) = pending.change {
                    do throws(Apple.CloudKit.Failure) {
                        records[id] = try coding.native(record)
                    } catch {
                        surface(error)
                        lines[scope]?.offered[change] = pending
                        continue
                    }
                }
                pendings[id] = pending
                changes.append(change)
                if case .delete(let root) = pending.change, scope == .private, let kind = root.name.kind, coding.rules.parents[kind] == nil, !coding.rules.privates.contains(kind) {
                    changes.append(.deleteRecord(root.share))
                }
            }
            guard transports[scope] != nil, !changes.isEmpty,
                let batch = await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes, recordProvider: { [records] id in records[id] })
            else {
                transports[scope]?.pend(lines[scope]?.tracked ?? [], isUntracked: lines[scope]?.signals != signals)
                return nil
            }
            for id in batch.recordsToSave.map(\.recordID) + batch.recordIDsToDelete {
                guard let pending = pendings[id] else { continue }
                lines[scope]?.flight[id] = pending
                lines[scope]?.offered[pending.change.native] = pending
            }
            return batch
        }

        private func next(
            in scope: CKDatabase.Scope,
            within isWanted: (CKSyncEngine.PendingRecordZoneChange) -> Bool
        ) async throws(Apple.CloudKit.Failure) -> [Sync.Pending] {
            var limit = Line.limit
            while true {
                let count = Cardinal(UInt(limit))
                let found = try await asking { () throws(Sync.Unavailable) in try await store.changes(limit: count) }
                guard let line = lines[scope] else { return [] }
                let own = found.filter { $0.change.id.scope == scope && line.isNew($0) && isWanted($0.change.native) }
                if own.count >= Line.limit || found.count < limit { return own }
                limit *= 4
            }
        }
    }

    extension Apple.CloudKit.Engine {
        private func settle(_ sent: Event.Sent, in scope: CKDatabase.Scope) async {
            var outcomes: [Sync.Outcome] = []
            var strays: [Sync.Change] = []
            for record in sent.saved {
                if let pending = lines[scope]?.land(record.recordID) {
                    outcomes.append(Sync.Outcome(pending, answer: .accepted(Sync.Record.Version(bytes: record.archive))))
                } else if let record = coding.record(record) {
                    strays.append(.save(record))
                }
            }
            for id in sent.deleted {
                if let pending = lines[scope]?.land(id) { outcomes.append(Sync.Outcome(pending, answer: .accepted(nil))) }
            }
            for (id, error) in sent.refused.merging(sent.kept, uniquingKeysWith: { first, _ in first }) {
                guard let pending = lines[scope]?.land(id) else { continue }
                let isSave = sent.refused[id] != nil
                guard let answer = await isSave ? answer(saved: id, error) : answer(deleted: id, error) else {
                    note(error, on: pending, in: scope)
                    continue
                }
                outcomes.append(Sync.Outcome(pending, answer: answer))
            }
            do throws(Apple.CloudKit.Failure) {
                let settled = outcomes
                try await writing { [store] () throws(Sync.Unavailable) in try await store.settle(settled) }
            } catch {
                surface(error)
            }
            let isSaved = !sent.saved.isEmpty || !sent.deleted.isEmpty
            for outcome in outcomes {
                switch outcome.answer {
                case .accepted: continue

                case .refused(.zone):
                    if outcome.pending.change.id.zone.owner == .current { transports[scope]?.save(CKRecordZone(zoneID: outcome.pending.change.id.zone.native)) }

                case .refused: break
                }
                lines[scope]?.isAgain = true
            }
            if isSaved { lines[scope]?.hasSaved = true }
            if !sent.saved.isEmpty, status.exceeded.contains(scope) { status.exceeded.remove(scope) }
            if !strays.isEmpty { await apply(Sync.Batch(changes: strays), from: scope) }
            transports[scope]?.pend(lines[scope]?.tracked ?? [], isUntracked: true)
        }

        private func note(_ error: CKError, on pending: Sync.Pending, in scope: CKDatabase.Scope) {
            switch error.code {
            case .quotaExceeded: status.exceeded.insert(scope)

            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .requestRateLimited, .notAuthenticated, .operationCancelled,
                .accountTemporarilyUnavailable:
                lines[scope]?.tracked.insert(pending.change.native)

            default: surface(.refused(error))
            }
        }

        private func answer(saved id: CKRecord.ID, _ error: CKError) async -> Sync.Outcome.Answer? {
            switch error.code {
            case .serverRecordChanged: error.serverRecord.flatMap { coding.record($0) }.map { .refused(.changed($0)) }
            case .zoneNotFound: .refused(.zone)
            case .unknownItem: .refused(.record)
            case .serverRejectedRequest: .refused(error.serverRecord.flatMap { coding.record($0) }.map { .changed($0) } ?? .rejected)
            case .referenceViolation: .refused(.reference(nil))
            case .permissionFailure: await served(id).map { .refused(.permission($0)) }
            case .batchRequestFailed: .refused(.batch)
            default: nil
            }
        }

        private func answer(deleted id: CKRecord.ID, _ error: CKError) async -> Sync.Outcome.Answer? {
            switch error.code {
            case .unknownItem, .zoneNotFound: .accepted(nil)
            case .referenceViolation: await served(id).map { .refused(.reference($0)) }
            case .permissionFailure: await served(id).map { .refused(.permission($0)) }
            case .batchRequestFailed: .refused(.batch)
            default: nil
            }
        }

        private func served(_ id: CKRecord.ID) async -> Sync.Record?? {
            do throws(Apple.CloudKit.Failure) {
                return .some(coding.record(try await cloud.database(holding: id.zoneID).records.find(id)))
            } catch {
                if error.code == .unknownItem || error.code == .zoneNotFound { return .some(nil) }
                surface(error)
                return nil
            }
        }
    }

    extension Apple.CloudKit.Engine {
        private func take(_ records: [CKRecord], deleted: [Event.Deletion], from scope: CKDatabase.Scope) async {
            var (changes, shares): ([Sync.Change], [Sync.Share]) = ([], [])
            var wanted: Set<CKRecord.ID> = []
            for record in records {
                if let share = record as? CKShare {
                    if let share = await self.share(share) { shares.append(share) }
                } else if let found = coding.record(record) {
                    changes.append(.save(found))
                    if let share = record.share?.recordID { wanted.insert(share) }
                }
            }
            for share in await missing(wanted.filter { roots[$0] == nil }, in: scope) {
                if let share = await self.share(share) { shares.append(share) }
            }
            let removed = Set(deleted.map(\.id))
            for deletion in deleted {
                guard deletion.type == CKRecord.SystemType.share else {
                    if deletion.id.recordName.contains(":") { changes.append(.delete(Sync.Record.ID(deletion.id))) }
                    continue
                }
                guard let root = roots.removeValue(forKey: deletion.id) ?? Sync.Record.ID(root: deletion.id) else { continue }
                changes.append(.leave(root))
                if root.zone.owner == .current, !removed.contains(root.native), case let served?? = await served(root.native) { changes.append(.save(served)) }
            }
            await apply(Sync.Batch(changes: changes, shares: shares), from: scope)
        }

        private func missing(_ ids: Set<CKRecord.ID>, in scope: CKDatabase.Scope) async -> [CKShare] {
            guard !ids.isEmpty else { return [] }
            let records = scope == .shared ? cloud.shared.records : cloud.private.records
            let names = Array(ids)
            var found: [CKShare] = []
            for start in stride(from: 0, to: names.count, by: Line.limit) {
                do throws(Apple.CloudKit.Failure) {
                    let results = try await records.list(Array(names[start..<min(start + Line.limit, names.count)]), keys: nil)
                    for case .success(let record) in results.values { if let share = record as? CKShare { found.append(share) } }
                } catch {
                    surface(error)
                }
            }
            return found
        }

        func share(_ share: CKShare) async -> Sync.Share? {
            var root = roots[share.recordID] ?? Sync.Record.ID(root: share.recordID)
            if root == nil {
                do throws(Apple.CloudKit.Failure) {
                    root = try await cloud.shares.metadata(.share(share), withRoot: false).root.map { Sync.Record.ID($0) }
                } catch {
                    surface(error)
                }
            }
            guard let root else { return nil }
            roots[share.recordID] = root
            return share.share(of: root)
        }

        private func lose(_ zones: [CKRecordZone.ID: CKDatabase.DatabaseChange.Deletion.Reason], from scope: CKDatabase.Scope) async {
            guard !zones.isEmpty else { return }
            var losses: [Sync.Zone: Sync.Zone.Loss] = [:]
            for (zone, reason) in zones {
                losses[Sync.Zone(zone)] = reason == .encryptedDataReset ? .reset : .deleted
            }
            roots = roots.filter { zones[$0.key.zoneID] == nil }
            await apply(Sync.Batch(losses: losses), from: scope)
            if zones[home.zoneID] != nil { transports[scope]?.save(home) }
        }
    }

    #if canImport(UIKit) && os(iOS)
        extension Apple.CloudKit.Engine {
            @MainActor public func send(onResignActive center: NotificationCenter = .default) async {
                await send(on: UIApplication.willResignActiveNotification, of: center) {
                    let identifier = UIApplication.shared.beginBackgroundTask()
                    return { UIApplication.shared.endBackgroundTask(identifier) }
                }
            }
        }
    #endif
#endif
