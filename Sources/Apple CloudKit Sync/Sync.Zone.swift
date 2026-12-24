#if Sync && canImport(CloudKit)
    import Apple_CloudKit
    import Sync

    extension Sync.Zone {
        init(_ id: CKRecordZone.ID) {
            self.init(name: id.zoneName, owner: id.ownerName == CKCurrentUserDefaultName ? .current : .other(id.ownerName))
        }

        var native: CKRecordZone.ID {
            switch owner {
            case .current: CKRecordZone.ID(zoneName: name, ownerName: CKCurrentUserDefaultName)
            case .other(let owner): CKRecordZone.ID(zoneName: name, ownerName: owner)
            }
        }
    }
#endif
