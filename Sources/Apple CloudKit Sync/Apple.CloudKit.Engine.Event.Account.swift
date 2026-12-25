#if Sync && canImport(CloudKit)
    package import Apple_CloudKit

    extension Apple.CloudKit.Engine.Event {
        package enum Account: Hashable, Sendable {
            case signedIn(CKRecord.ID)
            case signedOut(CKRecord.ID)
            case switched(from: CKRecord.ID, to: CKRecord.ID)
        }
    }
#endif
