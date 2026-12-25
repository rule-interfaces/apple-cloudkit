#if Sync && SQLite && canImport(CloudKit)
    import Apple_CloudKit_Sync
    import Apple_CloudKit_Sync_Test_Support
    import ISO_9075_2
    import SQL
    import Sync_SQLite
    import Testing

    @Suite(.timeLimit(.minutes(1))) struct `Apple.CloudKit.Engine Tests` {
        private func id(_ name: String) -> CKRecord.ID { CKRecord.ID(recordName: name, zoneID: Device.zone) }

        @Test func `inserts, updates and deletes`() async throws {
            let device = try await Device()
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')", at: 1)
            try await device.run("INSERT INTO item (id, title, listID) VALUES ('b', 'two', 'a')", at: 1)
            try await device.engine.send()
            #expect(await device.memory.names() == ["a:list", "b:item"])
            #expect(await device.memory.record("b:item")?.parent?.recordID == id("a:list"))
            try await device.run("UPDATE item SET title = 'three' WHERE id = 'b'", at: 2)
            try await device.engine.send()
            #expect(await device.memory.text("b:item") == "three")
            try await device.run("DELETE FROM list WHERE id = 'a'", at: 3)
            try await device.engine.send()
            #expect(await device.memory.names().isEmpty)
            #expect(try await device.waiting().isEmpty)
        }

        @Test func `more changes than one batch holds all reach the cloud in one send, parents first`() async throws {
            let device = try await Device()
            try await device.run("INSERT INTO list (id) WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 450) SELECT i FROM n")
            try await device.run("INSERT INTO item (id, listID) SELECT id, id FROM list")
            try await device.engine.send()
            #expect(await device.memory.names().count == 900)
            try await device.run("DELETE FROM list")
            try await device.engine.send()
            #expect(await device.memory.names().isEmpty)
        }

        @Test func `changes for one database are sent when the other fills the first part of the queue`() async throws {
            let device = try await Device()
            try await Theirs.list(device.memory)
            try await device.engine.fetch()
            try await device.run("INSERT INTO list (id) WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 450) SELECT i FROM n", at: 2)
            try await device.run("UPDATE item SET title = 'mine' WHERE id = 'y'", at: 3)
            try await device.engine.transports[.shared]?.send()
            #expect(await device.memory.text("y:item", "title", .shared) == "mine")
            #expect(await device.memory.names().isEmpty)
        }

        @Test func `saves a private record without a parent`() async throws {
            let device = try await Device()
            try await device.run("INSERT INTO list (id) VALUES ('a')")
            try await device.run("INSERT INTO note (id, title, listID) VALUES ('n', 'own', 'a')")
            try await device.engine.send()
            let note = try #require(await device.memory.record("n:note"))
            #expect(note.parent == nil && note.encryptedValues["listID"] as? String == "a")
        }

        @Test func `an edit between the batch and its answer is sent next, and never the old value twice`() async throws {
            let device = try await Device()
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')", at: 1)
            await device.engine.receive(.begins(.sending), from: .private)
            let batch = try #require(await device.engine.batch(for: .private))
            #expect(await device.engine.batch(for: .private) == nil)
            try await device.run("UPDATE list SET title = 'two' WHERE id = 'a'", at: 2)
            let saved = try await device.memory.save(batch.recordsToSave)
            await device.engine.receive(.sent(Apple.CloudKit.Engine.Event.Sent(saved: saved)), from: .private)
            #expect(try await device.waiting() == ["a:list"])
            let next = try #require(await device.engine.batch(for: .private))
            #expect(next.recordsToSave.map { $0.encryptedValues["title"] as? String } == ["two"])
            await device.engine.receive(.ends(.sending), from: .private)
        }

        @Test func `a row deleted after its batch and inserted again before the answer is saved`() async throws {
            let device = try await Device()
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')", at: 1)
            try await device.engine.send()
            try await device.run("DELETE FROM list WHERE id = 'a'", at: 2)
            await device.engine.receive(.begins(.sending), from: .private)
            let batch = try #require(await device.engine.batch(for: .private))
            #expect(batch.recordIDsToDelete.contains(id("a:list")))
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'two')", at: 3)
            try await device.memory.cloud.private.records.delete(id("a:list"))
            await device.engine.receive(.sent(Apple.CloudKit.Engine.Event.Sent(deleted: [id("a:list")])), from: .private)
            await device.engine.receive(.ends(.sending), from: .private)
            try await device.engine.send()
            #expect(await device.memory.text("a:list") == "two")
        }

        @Test func `a batch in a cancelled task leaves its records queued`() async throws {
            let device = try await Device()
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')")
            let task = Task {
                unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
                _ = await device.engine.batch(for: .private)
            }
            await task.value
            #expect(try await device.waiting() == ["a:list"])
            try await device.engine.send()
            #expect(await device.memory.names() == ["a:list"])
        }

        @Test func `a zone that is gone is saved again, with its records`() async throws {
            let device = try await Device()
            _ = try await device.memory.cloud.private.zones.delete(Device.zone)
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')")
            try await device.engine.send()
            #expect(await device.memory.names() == ["a:list"])
        }

        @Test func `a write made while another send is under way reaches the cloud`() async throws {
            let device = try await Device(exchange: .scheduled)
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')")
            async let first: Void = device.engine.send()
            try await device.run("INSERT INTO list (id, title) VALUES ('b', 'two')")
            try await first
            await device.status { await device.memory.names() == ["a:list", "b:list"] }
            #expect(await device.memory.names() == ["a:list", "b:list"])
        }

        @Test func `a send that iCloud refuses as changed is followed by a send that saves the merged record`() async throws {
            let (one, two) = try await pair()
            try await one.run("UPDATE list SET title = 'one' WHERE id = 'a'", at: 2)
            try await two.run("UPDATE list SET done = 1 WHERE id = 'a'", at: 3)
            try await one.engine.send()
            try await two.engine.send()
            let record = try #require(await one.memory.record("a:list"))
            #expect(record.encryptedValues["title"] as? String == "one" && record.encryptedValues["done"] as? Bool == true)
            #expect(try await two.titles() == ["a one", "b second"])
            #expect(try await two.waiting().isEmpty)
        }

        @Test func `a record that iCloud keeps refusing ends the send, and is sent at the next one`() async throws {
            let device = try await Device()
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')")
            for _ in 0..<50 { await device.memory.private.refuse(id("a:list"), .batchRequestFailed) }
            try await device.engine.send()
            #expect(try await device.waiting() == ["a:list"])
            #expect(await device.memory.names().isEmpty)
        }

        @Test func `a record refused for the room is told, and is sent again once a save succeeds`() async throws {
            let device = try await Device()
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')")
            await device.memory.private.refuse(id("a:list"), .quotaExceeded)
            try await device.engine.send()
            #expect(await device.engine.status.exceeded == [.private])
            #expect(try await device.waiting() == ["a:list"])
            try await device.run("INSERT INTO list (id, title) VALUES ('b', 'two')", at: 2)
            try await device.engine.send()
            #expect(await device.engine.status.exceeded.isEmpty)
            #expect(await device.memory.names() == ["a:list", "b:list"])
        }

        @Test(arguments: [CKError.Code.networkFailure, .zoneBusy, .serviceUnavailable, .requestRateLimited])
        func `a save that fails for a moment stays and is sent again`(code: CKError.Code) async throws {
            let device = try await Device()
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')")
            await device.memory.private.refuse(id("a:list"), code)
            try await device.engine.send()
            #expect(try await device.waiting() == ["a:list"])
            #expect((await device.engine.transports[.private] as? Apple.CloudKit.Memory.Transport)?.isWaiting == true)
            try await device.engine.send()
            #expect(await device.memory.names() == ["a:list"])
        }

        @Test func `no send starts after the engine stops`() async throws {
            let device = try await Device(exchange: .scheduled)
            await device.engine.stop()
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')")
            try await device.engine.send()
            #expect(await device.memory.names().isEmpty)
        }

        @Test func `an edit conflict does not hold up a new record, and neither does a deleted one`() async throws {
            let (one, two) = try await pair()
            try await one.run("UPDATE list SET title = 'one' WHERE id = 'a'", at: 2)
            try await one.run("DELETE FROM list WHERE id = 'b'", at: 2)
            try await one.engine.send()
            try await two.run("UPDATE list SET title = 'two'", at: 3)
            try await two.run("INSERT INTO list (id, title) VALUES ('c', 'new')", at: 3)
            try await two.engine.send()
            #expect(await one.memory.text("a:list") == "two")
            #expect(await one.memory.text("c:list") == "new")
        }

        @Test func `moving an item to a list that the other device deleted deletes the item`() async throws {
            let (one, two) = try await pair()
            try await one.run("INSERT INTO item (id, title, listID) VALUES ('i', 'thing', 'a')", at: 2)
            try await one.engine.send()
            try await two.engine.fetch()
            try await one.run("DELETE FROM list WHERE id = 'b'", at: 3)
            try await one.engine.send()
            try await two.run("UPDATE item SET listID = 'b' WHERE id = 'i'", at: 4)
            try await two.engine.send()
            try await two.engine.sync()
            try await one.engine.sync()
            #expect(await one.memory.names() == ["a:list"])
            for device in [one, two] {
                #expect(try await device.titles("item").isEmpty)
                #expect(try await device.titles() == ["a first"])
            }
        }

        @Test(arguments: [true, false])
        func `deleting a list that got an item elsewhere is refused, and the list comes back`(isSentFirst: Bool) async throws {
            let (one, two) = try await pair()
            try await one.run("INSERT INTO item (id, title, listID) VALUES ('i', 'thing', 'a')", at: 2)
            try await one.engine.send()
            try await two.run("DELETE FROM list WHERE id = 'a'", at: 3)
            if !isSentFirst { try await two.engine.fetch() }
            try await two.engine.send()
            try await two.engine.sync()
            #expect(await one.memory.names() == ["a:list", "b:list", "i:item"])
            #expect(try await two.titles() == ["a first", "b second"])
            #expect(try await two.titles("item") == ["i thing"])
        }

        private func pair() async throws -> (Device, Device) {
            let one = try await Device()
            try await one.run("INSERT INTO list (id, title) VALUES ('a', 'first'), ('b', 'second')", at: 1)
            try await one.engine.send()
            return (one, try await Device(one.memory))
        }

        @Test func `a deletion reaches every device, not only the first to fetch`() async throws {
            let (one, two) = try await pair()
            let three = try await Device(one.memory)
            try await one.run("DELETE FROM list WHERE id = 'a'", at: 2)
            try await one.engine.send()
            for device in [two, three] {
                try await device.engine.fetch()
                #expect(try await device.titles() == ["b second"])
            }
        }

        @Test func `the same row inserted on both devices becomes one record`() async throws {
            let (one, two) = try await pair()
            try await one.run("INSERT INTO list (id, title) VALUES ('c', 'one')", at: 2)
            try await two.run("INSERT INTO list (id, title, done) VALUES ('c', 'two', 1)", at: 3)
            for device in [one, two, one] { try await device.engine.sync() }
            for device in [one, two] { #expect(try await device.titles() == ["a first", "b second", "c two"]) }
        }

        @Test func `a child that comes before its parent waits, also over a restart of the engine`() async throws {
            let device = try await Device()
            let list = CKRecord.made("a:list", ["title": "one"])
            let item = CKRecord.made("b:item", ["title": "two", "listID": "a"], under: list)
            let saved = try await device.memory.save([list, item])
            await device.engine.receive(.fetched([saved[1]], deleted: []), from: .private)
            #expect(try await device.titles("item").isEmpty)
            await device.engine.stop()
            try await device.engine.start()
            await device.engine.receive(.fetched([saved[0]], deleted: []), from: .private)
            #expect(try await device.titles("item") == ["b two"])
            #expect(try await device.titles() == ["a one"])
            #expect(try await device.waiting().isEmpty)
        }

        @Test func `a record of a table this app does not have, and one with another kind of name, change nothing`() async throws {
            let device = try await Device()
            let outside = CKRecord(recordType: "other", recordID: id("plain"))
            outside.encryptedValues["title"] = "x"
            let untimed = CKRecord(recordType: "list", recordID: id("u:list"))
            untimed.encryptedValues["title"] = "x"
            try await device.memory.save([outside, untimed, .made("o:other", ["title": "x"])])
            try await device.engine.sync()
            #expect(try await device.titles().isEmpty)
            #expect(try await device.waiting().isEmpty)
            #expect(await device.memory.names() == ["o:other", "plain", "u:list"])
            #expect(await device.engine.status.failure == nil)
        }

        @Test func `a record that holds only the times under the earlier names is applied`() async throws {
            let device = try await Device()
            let record = CKRecord(recordType: "list", recordID: id("a:list"))
            for (key, value) in ["id": "a", "title": "old"] { record.encryptedValues[key] = value }
            record.encryptedValues["swiftsqlite_icloud_userModificationTime"] = Int64(5_000_000_000)
            record.encryptedValues["swiftsqlite_icloud_userModificationTime_title"] = Int64(5_000_000_000)
            try await device.memory.save([record])
            try await device.engine.fetch()
            #expect(try await device.titles() == ["a old"])
            #expect(try await device.sync.records()["a:list"]?.fields["title"]?.edited == Time.Instant(secondsSinceUnixEpoch: 5))
        }

        @Test func `records fetched in a cancelled task are stored`() async throws {
            let device = try await Device()
            let saved = try await device.memory.save([.made("a:list", ["title": "one"])])
            let task = Task {
                unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
                await device.engine.receive(.fetched(saved, deleted: []), from: .private)
            }
            await task.value
            #expect(try await device.titles() == ["a one"])
        }

        @Test(arguments: [false, true])
        func `what could not be written once is applied at the next event, and the place in the cloud waits for it`(isDeletion: Bool) async throws {
            let (one, two) = try await pair()
            await two.engine.stop()
            let failing = Failing(two.sync.store)
            let engine = Apple.CloudKit.Engine(two.memory, store: failing.store, rules: two.sync.rules)
            try await engine.start()
            if isDeletion { try await one.run("DELETE FROM list WHERE id = 'a'", at: 2) } else { try await one.run("INSERT INTO list (id, title) VALUES ('c', 'third')", at: 2) }
            try await one.engine.send()
            let before = try await two.sync.store.position()
            failing.fail(100)
            try await engine.fetch()
            #expect(try await two.titles() == ["a first", "b second"])
            #expect(try await two.sync.store.position() == before)
            #expect(await engine.status.failure != nil)
            failing.fail(0)
            try await engine.fetch()
            #expect(try await two.titles() == (isDeletion ? ["b second"] : ["a first", "b second", "c third"]))
            #expect(try await two.sync.store.position() != before)
        }

        @Test func `deleting the zone deletes its rows, and a reset of the encrypted data sends them again`() async throws {
            let (one, two) = try await pair()
            await one.memory.private.lose(Device.zone, .encryptedDataReset)
            try await one.engine.sync()
            #expect(try await one.titles() == ["a first", "b second"])
            #expect(await one.memory.names() == ["a:list", "b:list"])
            try await two.engine.sync()
            await one.memory.private.lose(Device.zone, .deleted)
            for device in [one, two] {
                try await device.engine.sync()
                #expect(try await device.titles().isEmpty)
            }
            #expect(await one.memory.names().isEmpty)
        }

        @Test func `uploads bytes as an asset and uploads them again when they change`() async throws {
            let (one, two) = try await pair()
            for (second, bytes) in [(2, "picture"), (3, "other")] as [(Int64, String)] {
                try await one.run("UPDATE list SET image = CAST(\(.text(bytes)) AS BLOB) WHERE id = 'a'", at: second)
                try await one.engine.send()
                let record = try #require(await one.memory.record("a:list"))
                #expect(record["image"] is CKAsset && (record.encryptedValues["image_hash"] as? Data)?.count == 32)
                try await two.engine.fetch()
                #expect(try await two.texts("SELECT image FROM list WHERE id = 'a'") == [bytes])
            }
        }

        @Test func `an asset that cannot be read keeps the last bytes, and comes with the next fetch`() async throws {
            let (one, two) = try await pair()
            try await one.run("UPDATE list SET image = CAST('picture' AS BLOB) WHERE id = 'a'", at: 2)
            try await one.engine.send()
            let record = try await one.memory.cloud.private.records.find(id("a:list"))
            let whole = try #require(record.copy() as? CKRecord)
            record["image"] = CKAsset(fileURL: URL(filePath: "/nowhere/picture"))
            await two.engine.receive(.fetched([record], deleted: []), from: .private)
            #expect(try await two.texts("SELECT coalesce(image, 'none') FROM list WHERE id = 'a'") == ["none"])
            try await two.run("UPDATE list SET title = 'mine' WHERE id = 'a'", at: 3)
            try await two.engine.send()
            #expect(await one.memory.record("a:list")?["image"] is CKAsset)
            await two.engine.receive(.fetched([whole], deleted: []), from: .private)
            #expect(try await two.texts("SELECT image FROM list WHERE id = 'a'") == ["picture"])
        }

        @Test func `an asset that comes before its parent record is written with it`() async throws {
            let device = try await Device()
            let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try Data("picture".utf8).write(to: folder)
            let list = CKRecord.made("a:list", ["title": "one"])
            list["image"] = CKAsset(fileURL: folder)
            list.encryptedValues["rulecodes_icloud_userModificationTime_image"] = Int64(1_000_000_000)
            try await device.memory.save([list])
            try await device.engine.fetch()
            #expect(try await device.texts("SELECT image FROM list") == ["picture"])
        }

        @Test func `rows written before the start, and while stopped, are sent once started`() async throws {
            let device = try await Device(isStarted: false)
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one'), ('b', 'two')", at: 1)
            #expect(await device.memory.names().isEmpty)
            try await device.engine.start()
            try await device.engine.sync()
            #expect(await device.memory.names() == ["a:list", "b:list"])
            await device.engine.stop()
            try await device.run("DELETE FROM list WHERE id = 'a'", at: 2)
            try await device.run("UPDATE list SET title = 'three' WHERE id = 'b'", at: 2)
            try await device.engine.start()
            try await device.engine.sync()
            #expect(await device.memory.names() == ["b:list"])
            #expect(await device.memory.text("b:list") == "three")
        }

        @Test func `the place in the cloud is kept over a restart, and nothing is fetched twice`() async throws {
            let (one, two) = try await pair()
            let position = try #require(try await two.sync.store.position())
            await two.engine.stop()
            try await two.engine.start()
            try await two.engine.fetch()
            #expect(try await two.sync.store.position() == position)
            try await one.run("INSERT INTO list (id, title) VALUES ('c', 'third')", at: 2)
            try await one.engine.send()
            try await two.engine.fetch()
            #expect(try await two.titles().count == 3)
        }

        @Test func `deleting a shared root while stopped deletes it and its share when one's own, and else only the share`() async throws {
            let device = try await Device()
            try await Theirs.list(device.memory)
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')", at: 1)
            try await device.engine.sync()
            _ = try await device.engine.share(device.id("a:list"))
            await device.engine.stop()
            try await device.run("DELETE FROM list", at: 5)
            try await device.engine.start()
            try await device.engine.send()
            #expect(await device.memory.names().isEmpty)
            #expect(await device.memory.names(.shared) == ["x:list", "y:item"])
        }

        @Test func `the status tells what runs`() async throws {
            let device = try await Device(isStarted: false)
            #expect(await !device.engine.status.isRunning)
            try await device.engine.start()
            #expect(await device.engine.status.isRunning)
            await device.engine.receive(.begins(.fetching), from: .private)
            await device.engine.receive(.begins(.sending), from: .shared)
            #expect(await device.engine.status.isFetching)
            #expect(await device.engine.status.isSending)
            await device.engine.receive(.ends(.fetching), from: .private)
            await device.engine.receive(.ends(.sending), from: .shared)
            #expect(await !device.engine.status.isFetching)
            #expect(await !device.engine.status.isSending)
        }

        @Test func `changes and deletions reach the cloud by themselves`() async throws {
            let device = try await Device(exchange: .scheduled)
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')")
            await device.status { await device.memory.names() == ["a:list"] }
            #expect(await device.memory.names() == ["a:list"])
            try await device.run("DELETE FROM list")
            await device.status { await device.memory.names().isEmpty }
            #expect(await device.memory.names().isEmpty)
        }

        @MainActor @Test func `changes in both databases are sent when the app leaves the front, and none while stopped`() async throws {
            let device = try await Device()
            try await Theirs.list(device.memory)
            try await device.engine.fetch()
            let (center, name) = (NotificationCenter(), Notification.Name("resign"))
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')", at: 2)
            try await device.run("UPDATE item SET title = 'mine' WHERE id = 'y'", at: 2)
            let task = Task.immediate { await device.engine.send(on: name, of: center) }
            center.post(name: name, object: nil)
            await device.status { await device.memory.text("y:item", "title", .shared) == "mine" }
            #expect(await device.memory.text("y:item", "title", .shared) == "mine")
            #expect(await device.memory.names() == ["a:list"])
            await device.engine.stop()
            try await device.run("INSERT INTO list (id, title) VALUES ('b', 'two')", at: 3)
            center.post(name: name, object: nil)
            task.cancel()
            await task.value
            #expect(await device.memory.names() == ["a:list"])
        }

        @Test func `rows are not uploaded while signed out, and are once signed in`() async throws {
            let device = try await Device(Apple.CloudKit.Memory(status: .noAccount))
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')")
            try await device.engine.sync()
            await device.memory.account.become(.available)
            #expect(await device.memory.names().isEmpty)
            await device.engine.sign(in: device.memory)
            try await device.engine.sync()
            #expect(await device.memory.names() == ["a:list"])
        }

        @Test func `a row added to a shared list while iCloud is unavailable is sent once it is back`() async throws {
            let device = try await Device()
            try await Theirs.list(device.memory)
            try await device.engine.fetch()
            await device.memory.account.become(.temporarilyUnavailable)
            try await device.run("INSERT INTO item (id, title, listID) VALUES ('m', 'mine', 'x')", at: 2)
            try await device.engine.send()
            await device.memory.account.become(.available)
            #expect(await device.memory.record("m:item", .shared) == nil)
            #expect(try await device.waiting() == ["m:item"])
            await device.engine.sign(in: device.memory)
            try await device.engine.sync()
            #expect(await device.memory.record("m:item", .shared)?.parent?.recordID.recordName == "x:list")
            #expect(try await device.waiting().isEmpty)
        }

        @Test func `signing out removes the rows, or keeps them and sends each again`() async throws {
            for rows in [Sync.Account.Rows.removed, .kept] {
                let device = try await Device(leaving: rows)
                try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')")
                try await device.engine.sync()
                await device.engine.sign(out: device.memory)
                #expect(try await device.titles() == (rows == .kept ? ["a one"] : []))
                #expect(try await device.sync.store.position() == nil)
                await device.memory.private.lose(Device.zone, .purged)
                await device.engine.sign(in: device.memory)
                #expect(try await device.waiting() == (rows == .kept ? ["a:list"] : []))
            }
        }

        @Test func `signing in uploads local rows and merges those already in the cloud`() async throws {
            let (one, two) = try await pair()
            await one.memory.account.become(.temporarilyUnavailable)
            try await two.run("INSERT INTO list (id, title) VALUES ('c', 'third')", at: 2)
            try await two.engine.send()
            await one.memory.account.become(.available)
            #expect(await one.memory.names() == ["a:list", "b:list"])
            await two.engine.sign(in: two.memory)
            try await two.engine.sync()
            #expect(await one.memory.names() == ["a:list", "b:list", "c:list"])
            #expect(try await two.titles() == ["a first", "b second", "c third"])
        }

        @Test func `signing out while the place in the cloud is written leaves no place of the old account`() async throws {
            let device = try await Device()
            await device.engine.stop()
            let gate = Gate()
            let inner = device.sync.store
            let store = Sync.Store(
                changes: { input throws(Sync.Unavailable) in try await inner.changes(limit: input.limit) },
                apply: { input throws(Sync.Unavailable) in
                    guard input.batch.position != nil else { throw Sync.Unavailable(reason: "the write failed") }
                    await gate.pass()
                    try await inner.apply(input.batch)
                },
                settle: { input throws(Sync.Unavailable) in try await inner.settle(input.outcomes) },
                account: { input throws(Sync.Unavailable) in try await inner.account(input.account) },
                position: { _ throws(Sync.Unavailable) in nil }
            )
            let engine = Apple.CloudKit.Engine(device.memory, store: store, rules: device.sync.rules)
            try await engine.start()
            let keeping = Task { await engine.receive(.state(Data("old".utf8)), from: .private) }
            await gate.arrival()
            await engine.receive(.account(.signedOut(CKRecord.ID(recordName: "_user"))), from: .private)
            await engine.receive(.fetched([CKRecord.made("n:list", ["title": "new"])], deleted: []), from: .private)
            gate.open()
            await keeping.value
            let position = try #require(try await inner.position())
            #expect(position.bytes == [Byte](utf8: "{}"))
        }

        @Test func `a zone lost while a share's root is asked for is not remembered as shared`() async throws {
            let device = try await Device()
            await device.engine.stop()
            let gate = Gate()
            let inner = device.memory.cloud
            let cloud = Apple.CloudKit(
                account: inner.account,
                public: inner.public,
                private: inner.private,
                shared: inner.shared,
                shares: Apple.CloudKit.Shares(
                    metadata: { input throws(Apple.CloudKit.Failure) in
                        let metadata = try await inner.shares.metadata(input.link, withRoot: input.isRootWanted)
                        await gate.pass()
                        return metadata
                    },
                    accept: { input throws(Apple.CloudKit.Failure) in try await inner.shares.accept(input.metadata) }
                )
            )
            let engine = Apple.CloudKit.Engine(device.memory, cloud: cloud, store: device.sync.store, rules: device.sync.rules)
            try await engine.start()
            let root = CKRecord.made("x:list", in: Theirs.zone, ["title": "theirs"])
            try await device.memory.save([CKShare(rootRecord: root, shareID: CKRecord.ID(recordName: "foreign", zoneID: Theirs.zone)), root])
            let share = try #require(await device.memory.record("foreign", .shared))
            let asking = Task { await engine.receive(.fetched([share], deleted: []), from: .shared) }
            await gate.arrival()
            await engine.receive(.lost([Theirs.zone: .deleted]), from: .shared)
            gate.open()
            await asking.value
            await engine.receive(.fetched([CKRecord.made("x:list", in: Theirs.zone, ["title": "again"], at: 2)], deleted: []), from: .shared)
            #expect(try await device.titles() == ["x again"])
            await engine.receive(.fetched([], deleted: [.init(id: share.recordID, type: CKRecord.SystemType.share)]), from: .shared)
            #expect(try await device.titles() == ["x again"])
        }
    }
#endif
