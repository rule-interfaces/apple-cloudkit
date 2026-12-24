#if Sync && SQLite && canImport(CloudKit)
    import Apple_CloudKit_Sync
    import Apple_CloudKit_Sync_Test_Support
    import ISO_9075_2
    import SQL
    import Sync_SQLite
    import Testing

    @Suite(.timeLimit(.minutes(1))) struct `Apple.CloudKit.Engine.Permission Tests` {
        private func invited(_ permission: CKShare.ParticipantPermission) async throws -> Device {
            let device = try await Device()
            try await Theirs.list(device.memory, permission)
            try await device.engine.fetch()
            return device
        }

        @Test(
            arguments: [
                "INSERT INTO item (id, title, listID) VALUES ('m', 'mine', 'x')", "DELETE FROM item WHERE id = 'y'", "UPDATE item SET title = 'mine' WHERE id = 'y'",
            ] as [ISO.`9075`.`2`.Fragment]
        )
        func `inserting, deleting and editing in a read-only shared list is rejected`(statement: ISO.`9075`.`2`.Fragment) async throws {
            let device = try await invited(.readOnly)
            await #expect(throws: ISO.`9075`.`3`.Error.self) { try await device.run(statement, at: 60) }
            #expect(try await device.titles("item") == ["y below"])
            #expect(try await device.waiting().isEmpty)
        }

        private func closed() async throws -> Device {
            let device = try await invited(.readWrite)
            let share = try #require(await device.memory.record("share-x:list", .shared) as? CKShare)
            share.allow(.readOnly)
            try await device.memory.save([share])
            return device
        }

        @Test func `creating a record when local has permission but CloudKit does not`() async throws {
            let device = try await closed()
            try await device.run("INSERT INTO item (id, title, listID) VALUES ('m', 'mine', 'x')", at: 60)
            try await device.engine.send()
            #expect(try await device.titles("item") == ["y below"])
            #expect(try await device.waiting().isEmpty)
            #expect(await !device.memory.names(.shared).contains("m:item"))
        }

        @Test func `editing a record when local has permission but CloudKit does not`() async throws {
            let device = try await closed()
            try await device.run("UPDATE list SET title = 'mine' WHERE id = 'x'", at: 60)
            try await device.engine.send()
            #expect(try await device.titles() == ["x theirs"])
            #expect(try await device.waiting().isEmpty)
            #expect(await device.memory.text("x:list", "title", .shared) == "theirs")
        }
    }
#endif
