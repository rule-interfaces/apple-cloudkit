#if canImport(CloudKit)
    import Apple_CloudKit
    import Apple_CloudKit_Test_Support
    import Testing

    @Suite struct `Apple.CloudKit.Memory.Changes Tests` {
        let memory = Apple.CloudKit.Memory()

        @Test func `changes after a place are what was saved and deleted since`() async throws {
            _ = try await memory.cloud.private.records.save([.example("1"), .example("2")])
            let first = try await memory.private.changes(after: Apple.CloudKit.Memory.Position())
            #expect(first.records.map(\.recordID.recordName) == ["1", "2"] && first.deleted.isEmpty)
            try await memory.cloud.private.records.delete(CKRecord.ID(recordName: "1"))
            _ = try await memory.cloud.private.records.save(.example("3"))
            let next = try await memory.private.changes(after: first.position)
            #expect(next.records.map(\.recordID.recordName) == ["3"] && next.deleted.keys.map(\.recordName) == ["1"])
            let last = try await memory.private.changes(after: next.position)
            #expect(last.records.isEmpty && last.deleted.isEmpty && last.lost.isEmpty)
        }

        @Test func `a lost zone is told once, and starts from nothing when it comes back`() async throws {
            let zone = CKRecordZone(zoneName: "zone")
            _ = try await memory.cloud.private.zones.save(zone)
            _ = try await memory.cloud.private.records.save(.example("1", in: zone.zoneID))
            let first = try await memory.private.changes(after: Apple.CloudKit.Memory.Position())
            await memory.private.lose(zone.zoneID, .encryptedDataReset)
            _ = try await memory.cloud.private.zones.save(zone)
            _ = try await memory.cloud.private.records.save(.example("2", in: zone.zoneID))
            let next = try await memory.private.changes(after: first.position)
            #expect(next.lost == [zone.zoneID: .encryptedDataReset] && next.records.map(\.recordID.recordName) == ["2"])
            #expect(try await memory.private.changes(after: next.position).lost.isEmpty)
        }

        @Test func `a refusal asked for is given once, for one record or for a whole request`() async throws {
            await memory.private.refuse(CKRecord.ID(recordName: "1"), .zoneBusy)
            #expect(try await memory.cloud.private.records.save([.example("1"), .example("2")], isAtomic: false) == ["1": .zoneBusy])
            await memory.private.fail(CKError(.networkFailure))
            await #expect(throws: Apple.CloudKit.Failure.self) { _ = try await memory.cloud.private.records.save([.example("1")]) }
            #expect(try await memory.cloud.private.records.save([.example("1")]) == [:])
        }
    }
#endif
