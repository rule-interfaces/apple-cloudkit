#if Sync && canImport(CloudKit)
    package import Apple_CloudKit

    extension Apple.CloudKit.Engine {
        package protocol Transport: Sendable {
            func pend(_ changes: Set<CKSyncEngine.PendingRecordZoneChange>, isUntracked: Bool)
            func save(_ zone: CKRecordZone)
            func fetch(_ zones: [CKRecordZone.ID]?) async throws(Apple.CloudKit.Failure)
            func send() async throws(Apple.CloudKit.Failure)
            func cancel() async
        }
    }
#endif
