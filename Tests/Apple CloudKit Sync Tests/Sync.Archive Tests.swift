#if Sync && SQLite && canImport(CloudKit)
    import Apple_CloudKit_Sync
    import Apple_CloudKit_Sync_Test_Support
    import ISO_9075_2
    import ISO_9075_3
    import Path
    import SQL
    import SQLite
    import SQLite_SQL
    import Sync_SQLite
    import Testing

    @Suite(.timeLimit(.minutes(1))) struct `Sync.Archive Tests` {
        private static func fixture(_ name: String) throws -> URL {
            try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appending(path: name)
        }

        private static func inside(_ body: (URL) async throws -> Void) async throws {
            let folder = FileManager.default.temporaryDirectory.appending(path: "taken-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            for (name, target) in [("app.sqlite", "app.sqlite"), ("metadata.sqlite", ".app.metadata-iCloud.example.sqlite")] {
                try FileManager.default.copyItem(at: fixture(name), to: folder.appending(path: target))
            }
            try await body(folder)
        }

        private static func device(_ folder: URL, _ memory: Apple.CloudKit.Memory = Apple.CloudKit.Memory()) async throws -> Device {
            var configuration = SQLite.Configuration()
            configuration.prepare { db throws(ISO.`9075`.`3`.Error) in try Sync.Database.attach(db) }
            let database = try SQLite.Database(path: Path::Path(validating: folder.appending(path: "app.sqlite").path()), configuration: configuration)
            return try await Device(memory, database, inheriting: Sync.Database.Inheritance(container: "iCloud.example", archive: .cloudKit), isStarted: false)
        }

        @Test func `a database that synced through the earlier engine is taken over, once`() async throws {
            try await Self.inside { folder in
                let device = try await Self.device(folder)
                #expect(try await Set(device.waiting()) == ["b:item", "d:list", "e:list", "z:list"])
                let changes = try await device.sync.store.changes(limit: .max).map(\.change)
                #expect(changes.contains(.delete(device.id("e:list"))) && changes.contains(.leave(device.id("z:list", in: Theirs.home))))
                #expect(try await device.titles() == ["a null", "d new", "x theirs"])
                #expect(try await device.titles("item") == ["b edited", "y below"])
                let shares = try await device.sync.shares()
                #expect(Set(shares.map(\.root)) == [device.id("a:list"), device.id("x:list", in: Theirs.home)])
                #expect(shares.first { $0.root.name == "x:list" }?.access == .read)
                let records = try await device.sync.records()
                for name in ["a:list", "b:item", "c:part", "n:note", "x:list", "y:item"] as [Sync.Record.Name] { #expect(records[name]?.version != nil) }
                #expect(records["a:list"]?.fields["title"] == Sync.Field(nil, edited: Time.Instant(secondsSinceUnixEpoch: 2)))
                #expect(records["a:list"]?.fields["image"]?.edited == Time.Instant(secondsSinceUnixEpoch: 1))
                #expect(try await device.sync.store.position() != nil)
                await #expect(throws: ISO.`9075`.`3`.Error.self) { try await device.run("UPDATE item SET title = 'mine' WHERE id = 'y'", at: 60) }
                device.sync.database.close()
                let again = try await Self.device(folder)
                #expect(try await Set(again.waiting()) == ["b:item", "d:list", "e:list", "z:list"])
                again.sync.database.close()
            }
        }

        @Test func `the engine state comes back as the same state for each database`() throws {
            let (text, numbers) = (Data("private".utf8).base64EncodedString(), Data("shared".utf8).map(String.init).joined(separator: ","))
            let position = try #require(try Sync.Archive.cloudKit.position(["2": #"{"data":"\#(text)"}"#, "3": #"{"data":[\#(numbers)]}"#]))
            let object = try JSONSerialization.jsonObject(with: Data(position.bytes.map(\.bitPattern)))
            let states = try #require(object as? [String: String])
            for (key, value) in ["private": "private", "shared": "shared"] {
                let state = try JSONSerialization.jsonObject(with: #require(Data(base64Encoded: states[key] ?? "")))
                #expect((state as? [String: String])?["data"] == Data(value.utf8).base64EncodedString())
            }
        }

        @Test func `a large engine state is stored in less than twice its size`() throws {
            let size = 1 << 20
            let state = Data(repeating: 7, count: size).base64EncodedString()
            let position = try #require(try Sync.Archive.cloudKit.position(["2": #"{"data":"\#(state)"}"#]))
            #expect(position.bytes.count < 2 * size)
        }

        @Test func `what was taken over goes on with the cloud`() async throws {
            try await Self.inside { folder in
                let memory = Apple.CloudKit.Memory()
                let device = try await Self.device(folder, memory)
                var served: [CKRecordZone.ID: [CKRecord]] = [:]
                for record in try await device.sync.records().values {
                    guard let version = record.version else { continue }
                    let native = try CKRecord.unarchived(version.bytes)
                    for key in native.allKeys() where native[key] is CKAsset { native[key] = nil }
                    native["_recordChangeTag"] = nil
                    if native.recordID.recordName == "x:list" { served[native.recordID.zoneID, default: []].append(CKShare.made(native, .readOnly)) }
                    served[native.recordID.zoneID, default: []].append(native)
                }
                served[Device.zone, default: []].append(.made("e:list", ["title": "erased"]))
                let left = CKRecord.made("z:list", in: Theirs.zone, ["title": "left"])
                served[Theirs.zone, default: []] += [CKShare.made(left), left]
                for records in served.values { try await memory.save(records) }
                let engine = Apple.CloudKit.Engine(memory, store: Failing(device.sync.store).placeless, rules: device.sync.rules)
                try await engine.start()
                try await engine.send()
                #expect(try await device.waiting().isEmpty)
                #expect(await memory.names() == ["a:list", "b:item", "c:part", "d:list", "n:note"])
                #expect(await memory.text("b:item") == "edited")
                #expect(await memory.text("d:list") == "new")
                #expect(await memory.names(.shared) == ["share-x:list", "x:list", "y:item", "z:list"])
                device.sync.database.close()
            }
        }

        @Test func `a record is written as the earlier engine wrote it`() async throws {
            let device = try await Device()
            try await device.run("INSERT INTO list (id, title, done, image) VALUES ('a', 'one', 1, CAST('picture' AS BLOB)), ('e', 'erased', NULL, NULL)", at: 1)
            try await device.run("INSERT INTO item (id, title, listID) VALUES ('b', 'two', 'a')", at: 1)
            try await device.run("INSERT INTO part (id, title, itemID) VALUES ('c', 'three', 'b')", at: 1)
            try await device.run("INSERT INTO note (id, title, listID) VALUES ('n', 'own', 'a')", at: 1)
            try await device.engine.send()
            try await device.run("UPDATE list SET title = NULL, done = 0 WHERE id = 'a'", at: 2)
            try await device.engine.send()
            let earlier = try JSONDecoder().decode([String: [String: String]].self, from: Data(contentsOf: Self.fixture("wire.json")))
            let records = try await device.memory.private.changes(after: Apple.CloudKit.Memory.Position()).records
            #expect(Wire.lines(records) == earlier)
        }
    }

    extension Failing {
        fileprivate var placeless: Sync.Store {
            let store = store
            return Sync.Store(
                changes: { input throws(Sync.Unavailable) in try await store.changes(limit: input.limit) },
                apply: { input throws(Sync.Unavailable) in try await store.apply(input.batch) },
                settle: { input throws(Sync.Unavailable) in try await store.settle(input.outcomes) },
                account: { input throws(Sync.Unavailable) in try await store.account(input.account) },
                position: { _ in nil }
            )
        }
    }
#endif
