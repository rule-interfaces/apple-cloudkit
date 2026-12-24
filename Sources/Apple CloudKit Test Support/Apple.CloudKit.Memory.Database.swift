#if canImport(CloudKit)
    public import Apple_CloudKit

    extension Apple.CloudKit.Memory {
        public actor Database {
            nonisolated public let scope: CKDatabase.Scope

            let account: Account

            let files: Files

            private var zones: [CKRecordZone.ID: Zone]

            private var tag = 0

            private var losses: [(id: CKRecordZone.ID, reason: CKDatabase.DatabaseChange.Deletion.Reason, tag: Int)] = []

            private var refusals: [CKRecord.ID: [CKError.Code]] = [:]

            public private(set) var failures: [CKError] = []

            init(scope: CKDatabase.Scope, account: Account, files: Files) {
                self.scope = scope
                self.account = account
                self.files = files
                self.zones = scope == .shared ? [:] : [.default: Zone()]
            }
        }
    }

    extension Apple.CloudKit.Memory.Database {
        public var records: [CKRecord] {
            zones.values.flatMap { $0.versions.values.map(\.record.copied) }.sorted { $0.recordID.recordName < $1.recordID.recordName }
        }

        nonisolated package var answers: Apple.CloudKit.Database {
            let database = self
            return Apple.CloudKit.Database(
                records: Apple.CloudKit.Records(
                    find: { input throws(Apple.CloudKit.Failure) in try await database.find(input.id) },
                    list: { input throws(Apple.CloudKit.Failure) in try await database.list(input.ids, keys: input.keys) },
                    modify: { input throws(Apple.CloudKit.Failure) in try await database.modify(input) }
                ),
                zones: Apple.CloudKit.Zones(
                    modify: { input throws(Apple.CloudKit.Failure) in try await database.modify(input) }
                )
            )
        }

        static let limit = 200
    }

    extension Apple.CloudKit.Memory.Database {
        public func refuse(_ id: CKRecord.ID, _ code: CKError.Code) { refusals[id, default: []].append(code) }

        public func fail(_ failure: CKError) { failures.append(failure) }

        public func lose(_ id: CKRecordZone.ID, _ reason: CKDatabase.DatabaseChange.Deletion.Reason) {
            guard zones.removeValue(forKey: id) != nil else { return }
            losses.append((id, reason, next()))
        }

        private func answer() throws(Apple.CloudKit.Failure) {
            guard !failures.isEmpty else { return }
            throw .refused(failures.removeFirst())
        }

        public func changes(
            after position: Apple.CloudKit.Memory.Position,
            in wanted: [CKRecordZone.ID]? = nil
        ) async throws(Apple.CloudKit.Failure) -> Apple.CloudKit.Memory.Changes {
            try await account.check()
            try answer()
            var position = position
            var lost: [CKRecordZone.ID: CKDatabase.DatabaseChange.Deletion.Reason] = [:]
            if wanted == nil {
                for loss in losses where loss.tag > position.losses {
                    lost[loss.id] = loss.reason
                    position[loss.id] = 0
                }
                position.losses = tag
            }
            var (records, deleted): ([CKRecord], [CKRecord.ID: CKRecord.RecordType]) = ([], [:])
            for id in (wanted ?? Array(zones.keys)).sorted(by: { ($0.ownerName, $0.zoneName) < ($1.ownerName, $1.zoneName) }) {
                guard let zone = zones[id] else { continue }
                let last = position[id]
                for version in zone.versions.values.filter({ $0.tag > last }).sorted(by: { $0.tag < $1.tag }) { records.append(try version.fetched(files: files)) }
                for (id, deletion) in zone.deletions where deletion.tag > last { deleted[id] = deletion.type }
                position[id] = tag
            }
            return Apple.CloudKit.Memory.Changes(records: records, deleted: deleted, lost: lost, position: position)
        }
    }

    extension Apple.CloudKit.Memory.Database {
        private func read(_ id: CKRecord.ID, keys: [CKRecord.FieldKey]?) throws(Apple.CloudKit.Failure) -> CKRecord {
            guard let zone = zones[id.zoneID] else { throw .refused(CKError(.zoneNotFound)) }
            guard let version = zone.versions[id] else { throw .refused(CKError(.unknownItem)) }
            return try version.fetched(keys, files: files)
        }

        private func readable() async throws(Apple.CloudKit.Failure) {
            guard scope != .public else { return }
            try await account.check()
        }

        func find(_ id: CKRecord.ID) async throws(Apple.CloudKit.Failure) -> CKRecord {
            try await readable()
            return try read(id, keys: nil)
        }

        func list(
            _ ids: [CKRecord.ID],
            keys: [CKRecord.FieldKey]?
        ) async throws(Apple.CloudKit.Failure) -> [CKRecord.ID: Result<CKRecord, Apple.CloudKit.Failure>] {
            try await readable()
            guard ids.count < Self.limit else { throw .refused(CKError(.limitExceeded)) }
            var results: [CKRecord.ID: Result<CKRecord, Apple.CloudKit.Failure>] = [:]
            for id in ids {
                results[id] = Result { () throws(Apple.CloudKit.Failure) in try read(id, keys: keys) }
            }
            return results
        }

        func modify(
            _ change: Apple.CloudKit.Zones.Modify.Input
        ) async throws(Apple.CloudKit.Failure) -> Apple.CloudKit.Outcome<CKRecordZone.ID, CKRecordZone> {
            try await account.check()
            var saved: [CKRecordZone.ID: Result<CKRecordZone, Apple.CloudKit.Failure>] = [:]
            var deleted: [CKRecordZone.ID: Result<Void, Apple.CloudKit.Failure>] = [:]
            for zone in change.zones {
                guard scope != .public || zone.zoneID == .default
                else {
                    saved[zone.zoneID] = .failure(.refused(CKError(.invalidArguments)))
                    continue
                }
                zones[zone.zoneID] = zones[zone.zoneID] ?? Apple.CloudKit.Memory.Zone()
                saved[zone.zoneID] = .success(zone)
            }
            for id in change.ids {
                guard zones[id] != nil else {
                    deleted[id] = .failure(.refused(CKError(.zoneNotFound)))
                    continue
                }
                lose(id, .deleted)
                deleted[id] = .success(())
            }
            return Apple.CloudKit.Outcome(saved: saved, deleted: deleted)
        }
    }

    extension Apple.CloudKit.Memory.Database {
        private func next() -> Int {
            tag += 1
            return tag
        }

        private func record(_ id: CKRecord.ID) -> CKRecord? {
            zones[id.zoneID]?.versions[id]?.record
        }

        private func root(of record: CKRecord) -> CKRecord {
            var root = record
            var seen: Set<CKRecord.ID> = [record.recordID]
            while let parent = root.parent, seen.insert(parent.recordID).inserted, let above = self.record(parent.recordID) {
                root = above
            }
            return root
        }

        private func assets(of record: CKRecord) throws(Apple.CloudKit.Failure) -> [CKRecord.FieldKey: Data] {
            var assets: [CKRecord.FieldKey: Data] = [:]
            for key in record.fields {
                guard let url = (record[key] as? CKAsset)?.fileURL else { continue }
                do throws(Apple.CloudKit.Failure) {
                    assets[key] = try files.load(url)
                } catch {
                    throw .refused(CKError(.assetFileNotFound))
                }
            }
            return assets
        }

        private func permit(_ record: CKRecord, among sent: [CKRecord]) throws(Apple.CloudKit.Failure) {
            if record is CKShare {
                let isRooted = sent.contains { $0.share?.recordID == record.recordID }
                guard scope != .public, isRooted || self.record(record.recordID) != nil
                else { throw .refused(CKError(.invalidArguments)) }
            } else if scope == .shared, record.parent == nil, record.share == nil {
                throw .refused(CKError(.permissionFailure))
            }
            guard zones[record.recordID.zoneID] != nil else { throw .refused(CKError(.zoneNotFound)) }
        }

        private func permitWrite(_ record: CKRecord, among ids: Set<CKRecord.ID>) throws(Apple.CloudKit.Failure) {
            if let parent = record.parent?.recordID, self.record(parent) == nil, !ids.contains(parent) {
                throw .refused(CKError(.referenceViolation))
            }
            guard !(record is CKShare), let id = root(of: record).share?.recordID, !ids.contains(id),
                let share = self.record(id) as? CKShare
            else { return }
            guard share.publicPermission == .readWrite || share.currentUserParticipant?.permission == .readWrite
            else { throw .refused(CKError(.permissionFailure)) }
        }

        private func conflict(_ code: CKError.Code, server: CKRecord, client: CKRecord) -> Apple.CloudKit.Failure {
            .refused(
                CKError(
                    code,
                    userInfo: [
                        CKRecordChangedErrorServerRecordKey: server.copied,
                        CKRecordChangedErrorClientRecordKey: client.copied,
                    ]
                )
            )
        }

        private func save(
            _ sent: CKRecord,
            among records: [CKRecord],
            policy: CKModifyRecordsOperation.RecordSavePolicy
        ) throws(Apple.CloudKit.Failure) -> CKRecord {
            let id = sent.recordID
            if let code = refusals[id]?.first {
                refusals[id]?.removeFirst()
                throw .refused(CKError(code))
            }
            let ids = Set(records.map(\.recordID))
            try permit(sent, among: records)
            let existing = zones[id.zoneID]?.versions[id]
            let compares = policy == .ifServerRecordUnchanged || sent is CKShare
            if existing == nil, sent.tag != nil { throw .refused(CKError(.unknownItem)) }
            if let existing, compares {
                guard let tag = sent.tag else { throw conflict(.serverRejectedRequest, server: existing.record, client: sent) }
                guard tag == existing.tag else { throw conflict(.serverRecordChanged, server: existing.record, client: sent) }
            }
            try permitWrite(sent, among: ids)
            let loaded = try assets(of: sent)
            let version =
                if let existing, !(sent is CKShare) {
                    existing.merging(
                        sent,
                        assets: loaded,
                        since: sent.tag.flatMap { zones[id.zoneID]?.history[id]?[$0] },
                        overwrites: policy == .allKeys,
                        tag: next()
                    )
                } else {
                    Apple.CloudKit.Memory.Version(sent, tag: next(), assets: loaded)
                }
            zones[id.zoneID]?.keep(version)
            if let parent = sent.parent?.recordID, !ids.contains(parent), let above = zones[parent.zoneID]?.versions[parent] {
                zones[parent.zoneID]?.keep(Apple.CloudKit.Memory.Version(above.record, tag: next(), assets: above.assets))
            }
            return try version.fetched(files: files)
        }

        private func delete(_ id: CKRecord.ID, among ids: Set<CKRecord.ID>) throws(Apple.CloudKit.Failure) {
            guard let zone = zones[id.zoneID] else { throw .refused(CKError(.zoneNotFound)) }
            guard zone.children(of: id).isSubset(of: ids) else { throw .refused(CKError(.referenceViolation)) }
            zones[id.zoneID]?.drop(id, tag: next())
        }

        func modify(
            _ change: Apple.CloudKit.Records.Modify.Input
        ) async throws(Apple.CloudKit.Failure) -> Apple.CloudKit.Outcome<CKRecord.ID, CKRecord> {
            try await account.check()
            try answer()
            guard change.records.count + change.ids.count < Self.limit else { throw .refused(CKError(.limitExceeded)) }
            let before = zones
            var saved: [CKRecord.ID: Result<CKRecord, Apple.CloudKit.Failure>] = [:]
            var deleted: [CKRecord.ID: Result<Void, Apple.CloudKit.Failure>] = [:]
            for record in change.records {
                saved[record.recordID] = Result { () throws(Apple.CloudKit.Failure) in
                    try save(record, among: change.records, policy: change.policy)
                }
            }
            for id in change.ids {
                deleted[id] = Result { () throws(Apple.CloudKit.Failure) in try delete(id, among: Set(change.ids)) }
            }
            guard change.isAtomic else { return Apple.CloudKit.Outcome(saved: saved, deleted: deleted) }
            let refused = Set(
                saved.filter { $0.value.isFailure }.map(\.key.zoneID) + deleted.filter { $0.value.isFailure }.map(\.key.zoneID)
            )
            for zone in refused { zones[zone] = before[zone] }
            let batch = Apple.CloudKit.Failure.refused(CKError(.batchRequestFailed))
            for (id, result) in saved where refused.contains(id.zoneID) && !result.isFailure { saved[id] = .failure(batch) }
            for (id, result) in deleted where refused.contains(id.zoneID) && !result.isFailure { deleted[id] = .failure(batch) }
            return Apple.CloudKit.Outcome(saved: saved, deleted: deleted)
        }
    }

    extension Apple.CloudKit.Memory.Database {
        func shared(_ link: Apple.CloudKit.Share.Link) async throws(Apple.CloudKit.Failure) -> (share: CKShare, root: CKRecord?)? {
            try await account.check()
            let found = zones.values.lazy.flatMap(\.versions.values).compactMap { $0.record as? CKShare }.first { share in
                switch link {
                case .url(let url): Apple.CloudKit.Memory.url(of: share.recordID) == url
                case .share(let sought): share.recordID == sought.recordID
                }
            }
            guard let found else { return nil }
            let root = zones[found.recordID.zoneID]?.versions.values.first { $0.record.share?.recordID == found.recordID }
            return ((found.copied as? CKShare) ?? found, try root?.fetched(files: files))
        }

        func admit(_ share: CKShare, root: CKRecord) async throws(Apple.CloudKit.Failure) -> CKShare {
            try await account.check()
            for record in [root, share] {
                let version = Apple.CloudKit.Memory.Version(record, tag: next(), assets: try assets(of: record))
                zones[record.recordID.zoneID, default: Apple.CloudKit.Memory.Zone()].keep(version)
            }
            return (share.copied as? CKShare) ?? share
        }
    }
#endif
