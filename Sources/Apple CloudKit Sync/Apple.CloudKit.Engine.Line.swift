#if Sync && canImport(CloudKit)
    import Apple_CloudKit
    import Sync

    extension Apple.CloudKit.Engine {
        struct Line: Sendable {
            var offered: [CKSyncEngine.PendingRecordZoneChange: Sync.Pending] = [:]
            var flight: [CKRecord.ID: Sync.Pending] = [:]
            var tracked: Set<CKSyncEngine.PendingRecordZoneChange> = []
            var isAgain = false
            var unapplied: [Sync.Batch] = []
            var signals = 0
            var activities: [Event.Activity: Int] = [:]
            var hasSaved = false
            var fruitless = 0
        }
    }

    extension Apple.CloudKit.Engine.Line {
        static let limit = 199

        static let rounds = 4

        mutating func land(_ id: CKRecord.ID) -> Sync.Pending? { flight.removeValue(forKey: id) }

        func isNew(_ pending: Sync.Pending) -> Bool { offered[pending.change.native] != pending }
    }

    extension Sync.Change {
        var native: CKSyncEngine.PendingRecordZoneChange {
            switch self {
            case .delete(let id): .deleteRecord(id.native)
            case .leave(let root): .deleteRecord(root.share)
            case .save(let record): .saveRecord(record.id.native)
            }
        }
    }

    extension CKSyncEngine.PendingRecordZoneChange {
        var id: CKRecord.ID? {
            switch self {
            case .saveRecord(let id), .deleteRecord(let id): id
            @unknown default: nil
            }
        }
    }
#endif
