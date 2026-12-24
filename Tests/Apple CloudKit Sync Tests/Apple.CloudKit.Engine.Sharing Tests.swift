#if Sync && SQLite && canImport(CloudKit)
    import Apple_CloudKit_Sync
    import Apple_CloudKit_Sync_Test_Support
    import ISO_9075_2
    import SQL
    import Sync_SQLite
    import Testing

    @Suite(.timeLimit(.minutes(1))) struct `Apple.CloudKit.Engine.Sharing Tests` {
        private func sent() async throws -> Device {
            let device = try await Device()
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')")
            try await device.run("INSERT INTO item (id, title, listID) VALUES ('b', 'two', 'a')")
            try await device.run("INSERT INTO note (id, title, listID) VALUES ('n', 'own', 'a')")
            try await device.engine.send()
            return device
        }

        private func invited(_ permission: CKShare.ParticipantPermission = .readWrite) async throws -> Device {
            let device = try await Device()
            try await Theirs.list(device.memory, permission)
            try await device.engine.fetch()
            return device
        }

        private func refusal<Value>(_ body: () async throws(Sync.Sharing.Refusal) -> Value) async -> Sync.Sharing.Refusal? {
            do throws(Sync.Sharing.Refusal) {
                _ = try await body()
                return nil
            } catch {
                return error
            }
        }

        @Test func `sharing a non-root record throws`() async throws {
            let device = try await sent()
            #expect(await refusal { () throws(Sync.Sharing.Refusal) in try await device.engine.share(device.id("b:item")) } == .child)
        }

        @Test func `sharing while the engine is stopped throws`() async throws {
            let device = try await sent()
            await device.engine.stop()
            #expect(
                await refusal { () throws(Sync.Sharing.Refusal) in try await device.engine.share(device.id("a:list")) }
                    == .unavailable(Sync.Unavailable(reason: "the engine does not run"))
            )
        }

        @Test func `sharing a record of an unsynchronized table throws`() async throws {
            let device = try await sent()
            #expect(await refusal { () throws(Sync.Sharing.Refusal) in try await device.engine.share(device.id("a:other")) } == .unsent)
        }

        @Test func `sharing a record of a private table throws`() async throws {
            let device = try await sent()
            #expect(await refusal { () throws(Sync.Sharing.Refusal) in try await device.engine.share(device.id("n:note")) } == .kept)
        }

        @Test func `sharing a record before it is synchronized throws`() async throws {
            let device = try await Device()
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')")
            #expect(await refusal { () throws(Sync.Sharing.Refusal) in try await device.engine.share(device.id("a:list")) } == .unsent)
        }

        @Test func `sharing a record of another owner throws`() async throws {
            let device = try await invited()
            #expect(await refusal { () throws(Sync.Sharing.Refusal) in try await device.engine.share(device.id("x:list", in: Theirs.home)) } == .foreign)
        }

        @Test func `unsharing a record that is not shared throws`() async throws {
            let device = try await sent()
            #expect(await refusal { () throws(Sync.Sharing.Refusal) in try await device.engine.sharing.end(device.id("a:list")) } == .unshared)
        }

        @Test func `shares a record`() async throws {
            let device = try await sent()
            let invitation = try await device.engine.share(device.id("a:list")) { $0[CKShare.SystemFieldKey.title] = "Join" }
            #expect(invitation.container == "iCloud.example" && invitation.share.recordID.recordName == "share-a:list")
            #expect(invitation.share[CKShare.SystemFieldKey.title] as? String == "Join")
            #expect(await device.memory.names() == ["a:list", "b:item", "n:note", "share-a:list"])
            #expect(await device.memory.record("a:list")?.share?.recordID == invitation.id)
            #expect(try await device.sync.shares().map(\.root) == [device.id("a:list")])
            #expect(try await device.waiting().isEmpty)
            try await device.run("UPDATE list SET title = 'later' WHERE id = 'a'", at: 9)
            try await device.engine.send()
            #expect(await device.memory.text("a:list") == "later")
            #expect(await device.memory.record("a:list")?.share?.recordID == invitation.id)
        }

        @Test func `sharing by access gives the permission, and a cloud without addresses gives no invitation`() async throws {
            let device = try await sent()
            for (access, permission) in [(Sync.Access.read, CKShare.ParticipantPermission.readOnly), (.write, .readWrite)] {
                let refusal = await refusal { () throws(Sync.Sharing.Refusal) in try await device.engine.sharing.share(device.id("a:list"), access: access) }
                #expect(refusal == .unavailable(Sync.Unavailable(reason: "the share has no address")))
                #expect((await device.memory.record("share-a:list") as? CKShare)?.publicPermission == permission)
            }
        }

        @Test func `records of private tables are not shared`() async throws {
            let device = try await sent()
            _ = try await device.engine.share(device.id("a:list"))
            #expect(await device.memory.record("b:item")?.parent?.recordID.recordName == "a:list")
            #expect(await device.memory.record("n:note")?.parent == nil)
        }

        @Test func `shares a parent created before its child`() async throws {
            let device = try await Device()
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')")
            try await device.engine.send()
            _ = try await device.engine.share(device.id("a:list"))
            try await device.run("INSERT INTO item (id, title, listID) VALUES ('b', 'two', 'a')", at: 3)
            try await device.engine.send()
            #expect(await device.memory.record("b:item")?.parent?.recordID.recordName == "a:list")
        }

        @Test func `shares a record twice`() async throws {
            let device = try await sent()
            let first = try await device.engine.share(device.id("a:list")) { $0[CKShare.SystemFieldKey.title] = "first" }
            let second = try await device.engine.share(device.id("a:list")) { $0.publicPermission = .readOnly }
            #expect(first.id == second.id && second.share[CKShare.SystemFieldKey.title] as? String == "first")
            #expect(try await device.sync.shares().count == 1)
        }

        @Test func `a share is made again when another device changed the record`() async throws {
            let device = try await sent()
            await device.memory.private.refuse(CKRecord.ID(recordName: "a:list", zoneID: Device.zone), .serverRecordChanged)
            _ = try await device.engine.share(device.id("a:list"))
            #expect(await device.memory.names().contains("share-a:list"))
        }

        @Test func `shares, unshares and shares a record again`() async throws {
            let device = try await sent()
            _ = try await device.engine.share(device.id("a:list"))
            try await device.engine.sharing.end(device.id("a:list"))
            #expect(await device.memory.names() == ["a:list", "b:item", "n:note"])
            #expect(try await device.sync.shares().isEmpty)
            #expect(try await device.titles() == ["a one"])
            _ = try await device.engine.share(device.id("a:list"))
            #expect(await device.memory.names() == ["a:list", "b:item", "n:note", "share-a:list"])
            #expect(try await device.sync.shares().count == 1)
        }

        @Test func `deletes a share`() async throws {
            let device = try await sent()
            let other = try await Device(device.memory)
            let invitation = try await device.engine.share(device.id("a:list"))
            try await other.engine.fetch()
            #expect(try await other.sync.shares().count == 1)
            try await device.memory.cloud.private.records.delete(invitation.id)
            for device in [device, other] {
                try await device.engine.sync()
                #expect(try await device.sync.shares().isEmpty)
                #expect(try await device.titles() == ["a one"])
            }
        }

        @Test func `deleting a root shared record the current user owns deletes the share and its records`() async throws {
            let device = try await sent()
            _ = try await device.engine.share(device.id("a:list"))
            try await device.run("DELETE FROM list WHERE id = 'a'", at: 5)
            try await device.engine.send()
            #expect(await device.memory.names().isEmpty)
            #expect(try await device.sync.shares().isEmpty)
            #expect(try await device.waiting().isEmpty)
        }

        @Test func `records of private tables stay in the private database`() async throws {
            let device = try await invited()
            try await device.run("INSERT INTO note (id, title, listID) VALUES ('n', 'own', 'x')", at: 3)
            try await device.engine.send()
            #expect(await device.memory.names() == ["n:note"])
            #expect(await device.memory.names(.shared) == ["share-x:list", "x:list", "y:item"])
        }

        @Test func `creates a record in an externally shared record`() async throws {
            let device = try await invited()
            #expect(try await device.titles() == ["x theirs"])
            #expect(try await device.titles("item") == ["y below"])
            try await device.run("INSERT INTO item (id, title, listID) VALUES ('m', 'mine', 'x')", at: 60)
            try await device.engine.send()
            #expect(await device.memory.names().isEmpty)
            let record = try #require(await device.memory.record("m:item", .shared))
            #expect(record.recordID.zoneID == Theirs.zone && record.parent?.recordID.recordName == "x:list")
        }

        @Test func `receives a share before its root record`() async throws {
            let device = try await Device()
            let root = CKRecord.made("x:list", in: Theirs.zone, ["title": "theirs"])
            let share = CKShare.made(root)
            let saved = try await device.memory.save([share, root])
            await device.engine.receive(.fetched([saved[0]], deleted: []), from: .shared)
            #expect(try await device.titles().isEmpty)
            await device.engine.receive(.fetched([saved[1]], deleted: []), from: .shared)
            #expect(try await device.titles() == ["x theirs"])
            #expect(try await device.sync.shares().map(\.root.name) == ["x:list"])
        }

        @Test func `a share that did not come with its root is asked for`() async throws {
            let device = try await Device()
            try await Theirs.list(device.memory, .readOnly)
            let root = try #require(await device.memory.record("x:list", .shared))
            await device.engine.receive(.fetched([root], deleted: []), from: .shared)
            #expect(try await device.sync.shares().map(\.access) == [.read])
        }

        @Test func `sharee creates multiple child records`() async throws {
            let device = try await invited()
            try await device.run("INSERT INTO item (id, title, listID) VALUES ('m', 'one', 'x'), ('o', 'two', 'x')", at: 60)
            try await device.run("INSERT INTO part (id, title, itemID) VALUES ('p', 'three', 'm'), ('q', 'four', 'o')", at: 60)
            try await device.engine.send()
            #expect(await device.memory.names(.shared) == ["m:item", "o:item", "p:part", "q:part", "share-x:list", "x:list", "y:item"])
        }

        @Test func `deletes a record in an externally shared record`() async throws {
            let device = try await invited()
            try await device.run("DELETE FROM item WHERE id = 'y'", at: 60)
            try await device.engine.send()
            #expect(await device.memory.names(.shared) == ["share-x:list", "x:list"])
        }

        private func waiting(_ device: Device) async throws -> URL {
            let root = CKRecord.made("x:list", in: Theirs.zone, ["title": "theirs"])
            let share = CKShare.made(root)
            try await device.memory.save([share, root])
            return Apple.CloudKit.Memory.url(of: share.recordID)
        }

        @Test func `accepts a share`() async throws {
            let device = try await Device()
            let metadata = try await device.memory.cloud.shares.metadata(.url(waiting(device)), withRoot: true)
            let share = try await device.engine.accept(metadata)
            #expect(share.root == device.id("x:list", in: Theirs.home) && share.access == .write)
            #expect(try await device.titles() == ["x theirs"])
            #expect(try await device.sync.shares().count == 1)
        }

        @Test func `accepts a share and creates a child record`() async throws {
            let device = try await Device()
            let invitation = try await Sync.Invitation(bytes: [Byte](utf8: waiting(device).absoluteString))
            _ = try await device.engine.sharing.accept(invitation)
            try await device.run("INSERT INTO item (id, title, listID) VALUES ('m', 'mine', 'x')", at: 60)
            try await device.engine.send()
            #expect(await device.memory.record("m:item", .shared)?.parent?.recordID.recordName == "x:list")
        }

        @Test func `an invitation that leads nowhere, or to another container, is refused`() async throws {
            let device = try await Device()
            let nowhere = Sync.Invitation(bytes: [Byte](utf8: "file:///none"))
            #expect(await refusal { () throws(Sync.Sharing.Refusal) in try await device.engine.sharing.accept(nowhere) } == .invitation)
            let other = try await Device(Apple.CloudKit.Memory(container: "iCloud.other"))
            let metadata = try await other.memory.cloud.shares.metadata(.url(waiting(other)), withRoot: true)
            #expect(await refusal { () throws(Sync.Sharing.Refusal) in try await device.engine.accept(metadata) } == .invitation)
        }

        @Test func `deleting a root shared record the current user does not own deletes only the share`() async throws {
            let device = try await invited()
            try await device.run("DELETE FROM list WHERE id = 'x'", at: 60)
            try await device.engine.send()
            #expect(await device.memory.names(.shared) == ["x:list", "y:item"])
            #expect(try await device.titles().isEmpty)
            #expect(try await device.titles("item").isEmpty)
        }

        @Test func `deleting a root shared record the current user does not own does not cascade to child records`() async throws {
            let device = try await invited()
            try await device.run("INSERT INTO part (id, title, itemID) VALUES ('p', 'deep', 'y')", at: 50)
            try await device.engine.send()
            try await device.run("DELETE FROM list WHERE id = 'x'", at: 60)
            #expect(try await device.waiting() == ["x:list"])
            try await device.engine.send()
            #expect(await device.memory.names(.shared) == ["p:part", "x:list", "y:item"])
        }

        @Test func `leaves a share`() async throws {
            let device = try await invited()
            try await device.engine.sharing.end(device.id("x:list", in: Theirs.home))
            #expect(try await device.titles().isEmpty)
            #expect(try await device.sync.shares().isEmpty)
            #expect(await !device.memory.names(.shared).contains("share-x:list"))
        }

        @Test func `receiving the deletion of a root shared record the current user does not own deletes the zone`() async throws {
            let device = try await invited()
            await device.memory.shared.lose(Theirs.zone, .deleted)
            try await device.engine.fetch()
            #expect(try await device.titles().isEmpty)
            #expect(try await device.titles("item").isEmpty)
            #expect(try await device.sync.shares().isEmpty)
        }

        private func moved(_ body: (Device) async throws -> Void = { _ in }) async throws -> Device {
            let device = try await invited()
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')", at: 2)
            try await device.run("INSERT INTO item (id, title, listID) VALUES ('b', 'two', 'a')", at: 2)
            try await device.run("INSERT INTO part (id, title, itemID) VALUES ('c', 'three', 'b')", at: 2)
            try await device.engine.send()
            try await body(device)
            try await device.run("UPDATE item SET listID = 'x' WHERE id = 'b'", at: 60)
            return device
        }

        @Test func `moves a child record from a private parent to a shared parent`() async throws {
            let device = try await moved()
            try await device.engine.send()
            #expect(await device.memory.names() == ["a:list"])
            #expect(await device.memory.names(.shared) == ["b:item", "c:part", "share-x:list", "x:list", "y:item"])
            #expect(await device.memory.text("c:part", "title", .shared) == "three")
            try await device.engine.sync()
            #expect(try await device.titles("item") == ["b two", "y below"])
        }

        @Test(arguments: [[CKDatabase.Scope.private, .shared], [.shared, .private]])
        func `another device receives the delete and the save of a move in either order`(order: [CKDatabase.Scope]) async throws {
            let device = try await invited()
            let other = try await Device(device.memory)
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')", at: 2)
            try await device.run("INSERT INTO item (id, title, listID) VALUES ('b', 'two', 'a')", at: 2)
            try await device.engine.send()
            try await other.engine.fetch()
            try await device.run("UPDATE item SET listID = 'x' WHERE id = 'b'", at: 60)
            try await device.engine.send()
            for scope in order { try await other.engine.transports[scope]?.fetch(nil) }
            #expect(try await other.texts("SELECT id || ' ' || listID FROM item ORDER BY id") == ["b x", "y x"])
            #expect(try await other.waiting().isEmpty)
        }

        @Test func `moves a child record from a shared parent to a private parent`() async throws {
            let device = try await invited()
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')", at: 2)
            try await device.run("UPDATE item SET listID = 'a' WHERE id = 'y'", at: 60)
            try await device.engine.send()
            #expect(await device.memory.names() == ["a:list", "y:item"])
            #expect(await device.memory.names(.shared) == ["share-x:list", "x:list"])
        }

        @Test func `moves a child record from a private parent to a shared parent while the engine is stopped`() async throws {
            let device = try await moved { await $0.engine.stop() }
            #expect(await device.memory.names() == ["a:list", "b:item", "c:part"])
            try await device.engine.start()
            try await device.engine.sync()
            #expect(await device.memory.names() == ["a:list"])
            #expect(await device.memory.names(.shared) == ["b:item", "c:part", "share-x:list", "x:list", "y:item"])
        }
    }
#endif
