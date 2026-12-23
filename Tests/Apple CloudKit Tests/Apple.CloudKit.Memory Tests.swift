#if canImport(CloudKit)
    import Apple_CloudKit
    import Apple_CloudKit_Test_Support
    import Testing

    @Suite
    struct `Apple.CloudKit.Memory Tests` {
        let memory = Apple.CloudKit.Memory()

        var cloud: Apple.CloudKit { memory.cloud }

        let unknown = CKRecordZone.ID(zoneName: "unknown")

        func names(_ database: Apple.CloudKit.Memory.Database) async -> [String] {
            await database.records.map(\.recordID.recordName)
        }

        @Test
        func `a record that is not there is refused`() async {
            #expect(await code { () async throws(Apple.CloudKit.Failure) in _ = try await cloud.private.records.find(CKRecord.ID(recordName: "A", zoneID: unknown)) } == .zoneNotFound)
            #expect(await code { () async throws(Apple.CloudKit.Failure) in _ = try await cloud.private.records.find(CKRecord.ID(recordName: "A")) } == .unknownItem)
        }

        @Test
        func `an asset comes back as another file with the same bytes`() async throws {
            let source = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try Data("image".utf8).write(to: source)
            let record = CKRecord.example("1")
            record["asset"] = CKAsset(fileURL: source)
            _ = try await cloud.private.records.save(record)
            try FileManager.default.removeItem(at: source)
            let fetched = try await cloud.private.records.find(record.recordID)
            let url = try #require((fetched["asset"] as? CKAsset)?.fileURL)
            #expect(url != source)
            #expect(try Data(contentsOf: url) == Data("image".utf8))
            fetched["title"] = "named"
            _ = try await cloud.private.records.save(fetched)
            let again = try await cloud.private.records.find(record.recordID)
            #expect(try Data(contentsOf: #require((again["asset"] as? CKAsset)?.fileURL)) == Data("image".utf8))
        }

        @Test
        func `an asset whose file is gone is refused`() async throws {
            let record = CKRecord.example("1")
            record["asset"] = CKAsset(fileURL: URL(filePath: "/nowhere/\(UUID().uuidString)"))
            #expect(try await cloud.private.records.save([record]) == ["1": .assetFileNotFound])
        }

        @Test
        func `a child is saved before its parent in one change, and not without it`() async throws {
            let parent = CKRecord.example("A")
            let child = CKRecord.example("B", type: "B", under: parent)
            #expect(try await cloud.private.records.save([child]) == ["B": .referenceViolation])
            #expect(await names(memory.private) == [])
            #expect(try await cloud.private.records.save([child, parent]) == [:])
            #expect(await names(memory.private) == ["A", "B"])
        }

        @Test
        func `a parent is deleted with its child, and not without it`() async throws {
            let parent = CKRecord.example("A")
            let child = CKRecord.example("B", under: parent)
            _ = try await cloud.private.records.save([child, parent])
            #expect(try await cloud.private.records.delete([parent.recordID]) == ["A": .referenceViolation])
            #expect(await names(memory.private) == ["A", "B"])
            #expect(try await cloud.private.records.delete([parent.recordID, child.recordID]) == [:])
            #expect(await names(memory.private) == [])
        }

        @Test
        func `an unknown zone refuses a save and a deletion, and an unknown record may be deleted`() async throws {
            let record = CKRecord.example("A", in: unknown)
            #expect(try await cloud.private.records.save([record]) == ["A": .zoneNotFound])
            #expect(try await cloud.private.records.delete([record.recordID]) == ["A": .zoneNotFound])
            #expect(try await cloud.private.records.delete([CKRecord.ID(recordName: "A")]) == [:])
            #expect(await code { () async throws(Apple.CloudKit.Failure) in try await cloud.private.zones.delete(unknown) } == .zoneNotFound)
        }

        @Test(arguments: [
            (CKAccountStatus.temporarilyUnavailable, CKError.Code.accountTemporarilyUnavailable),
            (.noAccount, .notAuthenticated), (.couldNotDetermine, .notAuthenticated), (.restricted, .notAuthenticated),
        ])
        func `without an account the private database refuses every call`(status: CKAccountStatus, refusal: CKError.Code) async throws {
            await memory.account.become(status)
            let id = CKRecord.ID(recordName: "1")
            #expect(try await cloud.account.status() == status)
            #expect(await code { () async throws(Apple.CloudKit.Failure) in _ = try await cloud.account.user() } == refusal)
            #expect(await code { () async throws(Apple.CloudKit.Failure) in _ = try await cloud.private.zones.modify(saving: [], deleting: []) } == refusal)
            #expect(await code { () async throws(Apple.CloudKit.Failure) in _ = try await cloud.private.records.save([]) } == refusal)
            #expect(await code { () async throws(Apple.CloudKit.Failure) in _ = try await cloud.private.records.find(id) } == refusal)
            #expect(await code { () async throws(Apple.CloudKit.Failure) in _ = try await cloud.private.records.list([id], keys: nil) } == refusal)
        }

        @Test
        func `the public database is read without an account, and holds the default zone only`() async throws {
            let record = CKRecord.example("1")
            _ = try await cloud.public.records.save(record)
            #expect(await code { () async throws(Apple.CloudKit.Failure) in _ = try await cloud.public.zones.save(CKRecordZone(zoneName: "own")) } == .invalidArguments)
            await memory.account.become(.noAccount)
            _ = try await cloud.public.records.find(record.recordID)
            #expect(await code { () async throws(Apple.CloudKit.Failure) in _ = try await cloud.public.records.save([record]) } == .notAuthenticated)
        }

        @Test
        func `a share is saved with its root first, and then alone`() async throws {
            let root = CKRecord.example("1")
            let share = CKShare(rootRecord: root, shareID: CKRecord.ID(recordName: "share"))
            #expect(try await cloud.private.records.save([share]) == ["share": .invalidArguments])
            #expect(try await cloud.private.records.save([share, root]) == [:])
            let fresh = try await cloud.private.records.find(share.recordID)
            #expect(try await cloud.private.records.save([fresh]) == [:])
        }

        @Test
        func `a deleted record cannot be saved from an old copy`() async throws {
            let record = CKRecord.example("1")
            let saved = try await cloud.private.records.save(record)
            try await cloud.private.records.delete(record.recordID)
            #expect(try await cloud.private.records.save([saved]) == ["1": .unknownItem])
        }

        @Test
        func `a record without a parent or a share does not go into the shared database`() async throws {
            #expect(try await cloud.shared.records.save([CKRecord.example("1")]) == ["1": .permissionFailure])
        }

        @Test(arguments: [CKCurrentUserDefaultName, "external.owner"])
        func `deleting a share leaves the records it shared`(owner: String) async throws {
            let zone = CKRecordZone(zoneID: CKRecordZone.ID(zoneName: "zone", ownerName: owner))
            let database = cloud.database(holding: zone.zoneID)
            _ = try await database.zones.save(zone)
            let root = CKRecord.example("A1", in: zone.zoneID)
            let child = CKRecord.example("B1", in: zone.zoneID, under: root)
            let share = CKShare(rootRecord: root, shareID: CKRecord.ID(recordName: "share", zoneID: zone.zoneID))
            #expect(try await database.records.save([share, root, child]) == [:])
            try await database.records.delete(share.recordID)
            #expect(await names(owner == CKCurrentUserDefaultName ? memory.private : memory.shared) == ["A1", "B1"])
        }

        @Test
        func `a share to read refuses a change of what it holds`() async throws {
            let zone = CKRecordZone(zoneID: CKRecordZone.ID(zoneName: "zone", ownerName: "someone"))
            _ = try await cloud.shared.zones.save(zone)
            let root = CKRecord.example("1", in: zone.zoneID)
            let share = CKShare(rootRecord: root, shareID: CKRecord.ID(recordName: "share", zoneID: zone.zoneID))
            share.publicPermission = .readOnly
            share.currentUserParticipant?.permission = .readOnly
            #expect(try await cloud.shared.records.save([share, root]) == [:])
            let child = CKRecord.example("2", in: zone.zoneID, under: root)
            #expect(try await cloud.shared.records.save([child]) == ["2": .permissionFailure])
            let writable = try #require(try await cloud.shared.records.find(share.recordID) as? CKShare)
            writable.publicPermission = .readWrite
            #expect(try await cloud.shared.records.save([writable]) == [:])
            #expect(try await cloud.shared.records.save([child]) == [:])
        }

        @Test
        func `an old copy is refused with both records, and an atomic change falls whole`() async throws {
            _ = try await cloud.private.records.save([CKRecord.example("1"), CKRecord.example("2")])
            let stale = try await cloud.private.records.find(CKRecord.ID(recordName: "2"))
            let fresh = try await cloud.private.records.find(CKRecord.ID(recordName: "2"))
            fresh["title"] = "newer"
            _ = try await cloud.private.records.save(fresh)
            let other = try await cloud.private.records.find(CKRecord.ID(recordName: "1"))
            other["title"] = "other"
            stale["title"] = "older"
            #expect(try await cloud.private.records.save([other, stale]) == ["1": .batchRequestFailed, "2": .serverRecordChanged])
            #expect(try await cloud.private.records.find(other.recordID).title == nil)
            #expect(try await cloud.private.records.save([other, stale], isAtomic: false) == ["2": .serverRecordChanged])
            #expect(try await cloud.private.records.find(other.recordID).title == "other")
            guard
                case .refused(let refusal) = try await cloud.private.records.modify(saving: [stale], deleting: [], policy: .ifServerRecordUnchanged, atomically: true)
                    .saved[stale.recordID].failure
            else {
                Issue.record("not refused")
                return
            }
            #expect(refusal.serverRecord?.title == "newer")
            #expect(refusal.clientRecord?.title == "older")
        }

        @Test
        func `a new record under a taken name is refused`() async throws {
            _ = try await cloud.private.records.save(CKRecord.example("1"))
            #expect(try await cloud.private.records.save([CKRecord.example("1")]) == ["1": .serverRejectedRequest])
        }

        @Test
        func `saving the changed keys keeps what another device changed`() async throws {
            let record = CKRecord.example("1", title: "title")
            record["note"] = "note"
            record.encryptedValues["secret"] = "secret"
            let mine = try await cloud.private.records.save(record)
            let theirs = try await cloud.private.records.find(record.recordID)
            theirs["title"] = "theirs"
            theirs.encryptedValues["secret"] = "their secret"
            _ = try await cloud.private.records.save(theirs)
            mine["note"] = nil
            let merged = try await cloud.private.records.save(mine, policy: .changedKeys)
            #expect(merged.title == "theirs")
            #expect(merged["note"] == nil)
            #expect(merged.encryptedValues["secret"] as? String == "their secret")
            let whole = try await cloud.private.records.save(mine, policy: .allKeys)
            #expect(whole.title == "title")
            #expect(whole.encryptedValues["secret"] as? String == "secret")
        }

        @Test
        func `the keys that were not fetched are kept`() async throws {
            let record = CKRecord.example("1", title: "title")
            record["note"] = "note"
            _ = try await cloud.private.records.save(record)
            let part = try #require(try await cloud.private.records.list([record.recordID], keys: ["title"])[record.recordID]?.get())
            #expect(part["note"] == nil)
            part["title"] = "changed"
            _ = try await cloud.private.records.save(part)
            let whole = try await cloud.private.records.find(record.recordID)
            #expect(whole.title == "changed")
            #expect(whole["note"] as? String == "note")
        }

        @Test
        func `a change or a list beyond the limit is refused`() async throws {
            let records = (1...400).map { CKRecord.example("\($0)") }
            #expect(await code { () async throws(Apple.CloudKit.Failure) in _ = try await cloud.private.records.save(records) } == .limitExceeded)
            #expect(await code { () async throws(Apple.CloudKit.Failure) in _ = try await cloud.private.records.list(records.map(\.recordID), keys: nil) } == .limitExceeded)
        }

        @Test(arguments: [true, false])
        func `changing a record that was given back changes nothing in the cloud`(isAtomic: Bool) async throws {
            let record = CKRecord.example("1", title: "original")
            let outcome = try await cloud.private.records.modify(saving: [record], deleting: [], policy: .ifServerRecordUnchanged, atomically: isAtomic)
            try outcome.saved(record.recordID)["title"] = "mutated"
            try await cloud.private.records.find(record.recordID)["title"] = "mutated"
            #expect(try await cloud.private.records.find(record.recordID).title == "original")
        }

        @Test
        func `an invitation is read by its share and by its address, and accepted`() async throws {
            let root = CKRecord.example("1", title: "original")
            let share = CKShare(rootRecord: root, shareID: CKRecord.ID(recordName: "share"))
            _ = try await cloud.private.records.save([share, root])
            let metadata = try await cloud.shares.metadata(.url(Apple.CloudKit.Memory.url(of: share.recordID)), withRoot: true)
            #expect(metadata.container == "iCloud.example")
            #expect(metadata.root == root.recordID)
            metadata.record?["title"] = "mutated"
            #expect(try await cloud.private.records.find(root.recordID).title == "original")
            #expect(try await cloud.shares.metadata(.share(share), withRoot: false).record == nil)
            #expect(await code { () async throws(Apple.CloudKit.Failure) in _ = try await cloud.shares.metadata(.url(URL(filePath: "/none")), withRoot: true) } == .unknownItem)

            let theirs = CKRecord.example("9", in: CKRecordZone.ID(zoneName: "theirs", ownerName: "someone"))
            let invitation = CKShare(rootRecord: theirs, shareID: CKRecord.ID(recordName: "share", zoneID: theirs.recordID.zoneID))
            _ = try await cloud.shares.accept(
                Apple.CloudKit.Share.Metadata(container: "iCloud.example", share: invitation, root: theirs.recordID, record: theirs)
            )
            #expect(await names(memory.shared) == ["9", "share"])
            #expect(
                await code { () async throws(Apple.CloudKit.Failure) in _ = try await cloud.shares.accept(Apple.CloudKit.Share.Metadata(container: "", share: invitation, root: nil, record: nil)) }
                    == .invalidArguments
            )
        }
    }

    extension Optional where Wrapped == Result<CKRecord, Apple.CloudKit.Failure> {
        fileprivate var failure: Apple.CloudKit.Failure? {
            guard case .failure(let failure)? = self else { return nil }
            return failure
        }
    }
#endif
