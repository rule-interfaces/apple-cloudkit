#if Sync && SQLite && canImport(CloudKit)
    import Apple_CloudKit_Sync
    import Sync_SQLite
    import Testing
    import Time

    @Suite struct `Apple.CloudKit.Engine.Coding Tests` {
        private func coding() throws -> Apple.CloudKit.Engine.Coding {
            Apple.CloudKit.Engine.Coding(rules: try Sync.Rules(home: Device.home, parents: ["item": "list", "note": "list"], links: ["item": "listID", "note": "listID"], privates: ["note"]))
        }

        private let moment = Time.Instant(secondsSinceUnixEpoch: 7)

        private func record(_ fields: [Sync.Field.Key: Sync.Value?], version: Sync.Record.Version? = nil) -> Sync.Record {
            Sync.Record(
                name: "b:item",
                kind: "item",
                place: Sync.Record.Place(zone: Device.home, parent: "a:list", chosen: moment),
                fields: fields.mapValues { Sync.Field($0, edited: moment) },
                version: version
            )
        }

        @Test func `every kind of value comes back as it was, a boolean as the integer iCloud keeps`() throws {
            var fields: [Sync.Field.Key: Sync.Value?] = [
                "listID": .text("a"), "text": .text("one"), "flag": .boolean(true), "none": nil, "count": .integer(3), "part": .real(1.5),
                "day": .instant(Time.Instant(secondsSinceUnixEpoch: 86_400)), "image": .asset(Sync.Asset([Byte](utf8: "picture"))),
            ]
            let native = try coding().native(record(fields))
            #expect(native.parent?.recordID.recordName == "a:list")
            #expect(native.encryptedValues["rulecodes_icloud_userModificationTime"] as? Int64 == 7_000_000_000)
            fields["flag"] = .integer(1)
            #expect(try coding().record(native) == record(fields))
        }

        @Test func `only a field newer than the cloud's is written over it`() throws {
            let first = try coding().native(record(["listID": .text("a"), "title": .text("one")]))
            first.write("theirs", for: "title", at: 9)
            let version = Sync.Record.Version(bytes: first.archive)
            let native = try coding().native(record(["listID": .text("a"), "title": .text("mine"), "extra": .text("new")], version: version))
            #expect(native.encryptedValues["title"] as? String == "theirs" && native.encryptedValues["extra"] as? String == "new")
            #expect(native.encryptedValues["rulecodes_icloud_userModificationTime"] as? Int64 == 9_000_000_000)
        }

        @Test func `the archive keeps the tag and the fields, and other bytes are no record`() throws {
            let native = CKRecord.made("a:list", ["title": "one"])
            native["_recordChangeTag"] = 3
            let read = try CKRecord.unarchived(native.archive)
            #expect(read.recordID == native.recordID && read.encryptedValues["title"] as? String == "one")
            #expect(try coding().record(read)?.version != nil && coding().record(CKRecord.made("a:list"))?.version == nil)
            #expect(throws: Sync.Unavailable.self) { try CKRecord.unarchived([Byte](utf8: "none")) }
        }

        @Test func `a private record has no parent, and a zone keeps its owner`() throws {
            let note = CKRecord.made("n:note", ["listID": "a"])
            #expect(try coding().record(note)?.place == Sync.Record.Place(root: Device.home))
            let item = CKRecord.made("y:item", in: Theirs.zone, ["listID": "x"])
            #expect(try coding().record(item)?.place == Sync.Record.Place(zone: Theirs.home, parent: "x:list", chosen: Time.Instant(secondsSinceUnixEpoch: 1)))
        }
    }
#endif
