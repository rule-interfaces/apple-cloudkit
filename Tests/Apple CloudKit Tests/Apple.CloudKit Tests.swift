#if canImport(CloudKit)
    import Apple_CloudKit
    import Apple_CloudKit_Test_Support
    import Testing

    @Suite
    struct `Apple.CloudKit Tests` {
        @Test
        func `a program saves one record to the public database and reads it back`() async throws {
            let cloud = Apple.CloudKit.Memory().cloud
            let record = CKRecord.example("1", title: "first")
            let saved = try await cloud.public.records.save(record)
            #expect(saved.title == "first")
            #expect(try await cloud.public.records.find(record.recordID).title == "first")
            #expect(await code { () async throws(Apple.CloudKit.Failure) in _ = try await cloud.private.records.find(record.recordID) } == .unknownItem)
        }

        @Test
        func `one call is replaced and the others stay`() async throws {
            let memory = Apple.CloudKit.Memory()
            let base = memory.cloud.private.records
            let replaced = Apple.CloudKit.Records(
                find: { _ throws(Apple.CloudKit.Failure) in throw .refused(CKError(.networkUnavailable)) },
                list: { input throws(Apple.CloudKit.Failure) in try await base.list(input.ids, keys: input.keys) },
                modify: { input throws(Apple.CloudKit.Failure) in
                    try await base.modify(saving: input.records, deleting: input.ids, policy: input.policy, atomically: input.isAtomic)
                }
            )
            let record = CKRecord.example("1", title: "kept")
            _ = try await replaced.save(record)
            #expect(await code { () async throws(Apple.CloudKit.Failure) in _ = try await replaced.find(record.recordID) } == .networkUnavailable)
            let listed = try await replaced.list([record.recordID], keys: nil)
            #expect(try listed[record.recordID]?.get().title == "kept")
            #expect(try await memory.cloud.private.records.find(record.recordID).title == "kept")
        }

        @Test
        func `a zone of the current user is in the private database and another's in the shared one`() async throws {
            let cloud = Apple.CloudKit.Memory().cloud
            let own = CKRecordZone(zoneName: "own")
            let theirs = CKRecordZone(zoneID: CKRecordZone.ID(zoneName: "theirs", ownerName: "someone"))
            _ = try await cloud.database(holding: own.zoneID).zones.save(own)
            _ = try await cloud.database(holding: theirs.zoneID).zones.save(theirs)
            try await cloud.private.zones.delete(own.zoneID)
            try await cloud.shared.zones.delete(theirs.zoneID)
        }

        @Test
        func `an error of another kind keeps its kind`() {
            struct Odd: Swift.Error {}
            guard case .interrupted = Apple.CloudKit.Failure(CancellationError()) else {
                Issue.record("not interrupted")
                return
            }
            guard case .system(let odd) = Apple.CloudKit.Failure(Odd()), odd is Odd else {
                Issue.record("not the system's")
                return
            }
            #expect(Apple.CloudKit.Failure(CKError(.quotaExceeded)).code == .quotaExceeded)
            #expect(Apple.CloudKit.Failure.interrupted.code == nil)
        }

        @Test
        func `an identifier without an answer is unanswered`() {
            let outcome = Apple.CloudKit.Outcome<CKRecord.ID, CKRecord>(saved: [:], deleted: [:])
            #expect(throws: Apple.CloudKit.Failure.self) { try outcome.saved(CKRecord.ID(recordName: "1")) }
            #expect(throws: Apple.CloudKit.Failure.self) { try outcome.deleted(CKRecord.ID(recordName: "1")) }
        }
    }
#endif
