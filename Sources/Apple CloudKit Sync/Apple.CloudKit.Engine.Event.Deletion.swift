#if Sync && canImport(CloudKit)
    package import Apple_CloudKit

    extension Apple.CloudKit.Engine.Event {
        package struct Deletion: Hashable, Sendable {
            package let id: CKRecord.ID
            package let type: CKRecord.RecordType

            package init(id: CKRecord.ID, type: CKRecord.RecordType) {
                self.id = id
                self.type = type
            }
        }
    }
#endif
