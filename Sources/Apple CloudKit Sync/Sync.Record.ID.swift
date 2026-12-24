#if Sync && canImport(CloudKit)
    import Apple_CloudKit
    import Sync

    extension Sync.Record.ID {
        private static let mark = "share-"

        init(_ id: CKRecord.ID) { self.init(name: Sync.Record.Name(_unchecked: id.recordName), zone: Sync.Zone(id.zoneID)) }

        init?(root share: CKRecord.ID) {
            guard share.recordName.hasPrefix(Self.mark) else { return nil }
            self.init(name: Sync.Record.Name(_unchecked: String(share.recordName.dropFirst(Self.mark.count))), zone: Sync.Zone(share.zoneID))
        }

        var native: CKRecord.ID { CKRecord.ID(recordName: name.underlying, zoneID: zone.native) }

        var share: CKRecord.ID { CKRecord.ID(recordName: Self.mark + name.underlying, zoneID: zone.native) }

        var scope: CKDatabase.Scope { zone.owner == .current ? .private : .shared }
    }

    extension Tagged where Tag == Sync.Record, Underlying == String {
        var kind: Sync.Record.Kind? { underlying.lastIndex(of: ":").map { Sync.Record.Kind(_unchecked: String(underlying[underlying.index(after: $0)...])) } }
    }
#endif
