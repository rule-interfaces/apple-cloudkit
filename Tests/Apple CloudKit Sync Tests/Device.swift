#if Sync && SQLite && canImport(CloudKit)
    import Apple_CloudKit_Sync
    import Apple_CloudKit_Sync_Test_Support
    import ISO_9075_2
    import ISO_9075_3
    import SQL
    import SQLite
    import SQLite_SQL
    import Sync_SQLite

    struct Device: Sendable {
        let sync: Sync.Database
        let engine: Apple.CloudKit.Engine
        let memory: Apple.CloudKit.Memory
        let moment: Moment

        init(
            _ memory: Apple.CloudKit.Memory = Apple.CloudKit.Memory(),
            _ database: SQLite.Database? = nil,
            inheriting inheritance: Sync.Database.Inheritance? = nil,
            leaving: Sync.Account.Rows = .removed,
            exchange: Apple.CloudKit.Memory.Exchange = .requested,
            isStarted: Bool = true
        ) async throws {
            let moment = Moment()
            let database = try database ?? SQLite.Database()
            try await database.write { db throws(ISO.`9075`.`3`.Error) in
                try db.execute(script: Schema.tables)
            }
            let sync = try await Sync.Database(
                database,
                tables: Schema.List.self,
                Schema.Item.self,
                Schema.Part.self,
                Schema.Tag.self,
                privates: Schema.Note.self,
                home: Self.home,
                inheriting: inheritance,
                now: { moment.now }
            )
            self.sync = sync
            self.moment = moment
            self.memory = memory
            engine = Apple.CloudKit.Engine(memory, store: sync.store, rules: sync.rules, leaving: leaving, exchange: exchange, edits: { sync.edits })
            guard isStarted else { return }
            try await engine.start()
            try await engine.sync()
        }
    }

    extension Device {
        static let home = Sync.Zone(name: "codes.rule.SQLite.defaultZone")

        static let zone = CKRecordZone.ID(zoneName: "codes.rule.SQLite.defaultZone")

        func run(_ statement: ISO.`9075`.`2`.Fragment, at second: Int64? = nil) async throws(ISO.`9075`.`3`.Error) {
            if let second { moment.set(second) }
            try await sync.database.write(transaction: .opened) { db throws(ISO.`9075`.`3`.Error) in _ = try db.execute(statement) }
        }

        func texts(_ statement: ISO.`9075`.`2`.Fragment) async throws -> [String] {
            try await sync.database.read { db throws(ISO.`9075`.`3`.Error) in
                try db.fetchAll(statement) { row throws(ISO.`9075`.`3`.Error) in
                    switch try row.value(at: 0) {
                    case .text(let text): text
                    case .int(let value): "\(value)"
                    case .null: "null"
                    case .blob(let bytes): String(decoding: bytes.map(\.bitPattern), as: UTF8.self)
                    default: "other"
                    }
                }
            }
        }

        func titles(_ table: String = "list") async throws -> [String] {
            try await texts("SELECT id || ' ' || coalesce(title, 'null') FROM \(quote: table) ORDER BY id")
        }

        func waiting() async throws -> [String] { try await sync.store.changes(limit: .max).map(\.change.id.name.underlying) }

        func id(_ name: String, in zone: Sync.Zone = home) -> Sync.Record.ID { Sync.Record.ID(name: Sync.Record.Name(_unchecked: name), zone: zone) }

        func status(until condition: () async -> Bool) async {
            for await _ in await engine.statuses {
                if await condition() { return }
            }
        }
    }

    extension Apple.CloudKit.Memory {
        func names(_ scope: CKDatabase.Scope = .private) async -> [String] { await database(scope).records.map(\.recordID.recordName) }

        func record(_ name: String, _ scope: CKDatabase.Scope = .private) async -> CKRecord? { await database(scope).records.first { $0.recordID.recordName == name } }

        func text(_ name: String, _ field: String = "title", _ scope: CKDatabase.Scope = .private) async -> String? {
            await record(name, scope)?.encryptedValues[field] as? String
        }

        private func database(_ scope: CKDatabase.Scope) -> Database { scope == .shared ? shared : `private` }

        @discardableResult
        func save(_ records: [CKRecord]) async throws(Apple.CloudKit.Failure) -> [CKRecord] {
            guard let zone = records.first?.recordID.zoneID else { return [] }
            let database = cloud.database(holding: zone)
            _ = try await database.zones.save(CKRecordZone(zoneID: zone))
            let outcome = try await database.records.modify(saving: records, deleting: [], policy: .changedKeys, atomically: true)
            var saved: [CKRecord] = []
            for record in records { saved.append(try outcome.saved(record.recordID)) }
            return saved
        }
    }

    extension CKRecord {
        static func made(_ name: String, in zone: CKRecordZone.ID = Device.zone, _ fields: [String: String] = [:], at second: Int64 = 1, under parent: CKRecord? = nil) -> CKRecord {
            let parts = name.split(separator: ":").map(String.init)
            let record = CKRecord(recordType: parts[1], recordID: CKRecord.ID(recordName: name, zoneID: zone))
            for (key, value) in fields.merging(["id": parts[0]], uniquingKeysWith: { first, _ in first }) { record.write(value, for: key, at: second) }
            record.parent = parent.map { CKRecord.Reference(recordID: $0.recordID, action: .none) }
            return record
        }

        func write(_ value: String?, for key: String, at second: Int64) {
            encryptedValues[key] = value
            encryptedValues["rulecodes_icloud_userModificationTime_\(key)"] = second * 1_000_000_000
            encryptedValues["rulecodes_icloud_userModificationTime"] = second * 1_000_000_000
        }
    }

    extension CKShare {
        func allow(_ permission: CKShare.ParticipantPermission) {
            publicPermission = permission
            currentUserParticipant?.permission = permission
        }

        static func made(_ root: CKRecord, _ permission: CKShare.ParticipantPermission = .readWrite) -> CKShare {
            let share = CKShare(rootRecord: root, shareID: CKRecord.ID(recordName: "share-\(root.recordID.recordName)", zoneID: root.recordID.zoneID))
            share.allow(permission)
            return share
        }
    }

    enum Theirs {
        static let zone = CKRecordZone.ID(zoneName: "external.zone", ownerName: "external.owner")

        static let home = Sync.Zone(name: "external.zone", owner: .other("external.owner"))

        static func list(_ memory: Apple.CloudKit.Memory, _ permission: CKShare.ParticipantPermission = .readWrite) async throws {
            let root = CKRecord.made("x:list", in: zone, ["title": "theirs"])
            let item = CKRecord.made("y:item", in: zone, ["title": "below", "listID": "x"], under: root)
            try await memory.save([CKShare.made(root, permission), root, item])
        }
    }
#endif
