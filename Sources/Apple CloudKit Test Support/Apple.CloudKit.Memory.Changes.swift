#if canImport(CloudKit)
    public import Apple_CloudKit

    extension Apple.CloudKit.Memory {
        public struct Changes: Sendable {
            public let records: [CKRecord]

            public let deleted: [CKRecord.ID: CKRecord.RecordType]

            public let lost: [CKRecordZone.ID: CKDatabase.DatabaseChange.Deletion.Reason]

            public let position: Position
        }
    }
#endif
