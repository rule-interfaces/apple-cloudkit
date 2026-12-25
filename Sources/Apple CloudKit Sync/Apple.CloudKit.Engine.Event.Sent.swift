#if Sync && canImport(CloudKit)
    package import Apple_CloudKit

    extension Apple.CloudKit.Engine.Event {
        package struct Sent: Sendable {
            package let saved: [CKRecord]
            package let refused: [CKRecord.ID: CKError]
            package let deleted: [CKRecord.ID]
            package let kept: [CKRecord.ID: CKError]

            package init(saved: [CKRecord] = [], refused: [CKRecord.ID: CKError] = [:], deleted: [CKRecord.ID] = [], kept: [CKRecord.ID: CKError] = [:]) {
                self.saved = saved
                self.refused = refused
                self.deleted = deleted
                self.kept = kept
            }
        }
    }
#endif
