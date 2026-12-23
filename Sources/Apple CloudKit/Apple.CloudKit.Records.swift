public import CloudKit
public import Interface

extension Apple.CloudKit {
    @Interface
    public struct Records: Records.Interface, Sendable {
        public protocol Interface {
            func find(_ id: CKRecord.ID) async throws(Apple.CloudKit.Failure) -> CKRecord

            func list(
                _ ids: [CKRecord.ID],
                keys: [CKRecord.FieldKey]?
            ) async throws(Apple.CloudKit.Failure) -> [CKRecord.ID: Result<CKRecord, Apple.CloudKit.Failure>]

            func modify(
                saving records: [CKRecord],
                deleting ids: [CKRecord.ID],
                policy: CKModifyRecordsOperation.RecordSavePolicy,
                atomically isAtomic: Bool
            ) async throws(Apple.CloudKit.Failure) -> Apple.CloudKit.Outcome<CKRecord.ID, CKRecord>
        }
    }
}

extension Apple.CloudKit.Records {
    public static func database(_ database: CKDatabase) -> Self {
        Self(
            find: { input throws(Apple.CloudKit.Failure) in
                try await Apple.CloudKit.Failure.lift { try await database.record(for: input.id) }
            },
            list: { input throws(Apple.CloudKit.Failure) in
                try await Apple.CloudKit.Failure.lift { try await database.records(for: input.ids, desiredKeys: input.keys) }
                    .mapValues { $0.mapError(Apple.CloudKit.Failure.init) }
            },
            modify: { input throws(Apple.CloudKit.Failure) in
                let results = try await Apple.CloudKit.Failure.lift {
                    try await database.modifyRecords(
                        saving: input.records,
                        deleting: input.ids,
                        savePolicy: input.policy,
                        atomically: input.isAtomic
                    )
                }
                return Apple.CloudKit.Outcome(
                    saved: results.saveResults.mapValues { $0.mapError(Apple.CloudKit.Failure.init) },
                    deleted: results.deleteResults.mapValues { $0.mapError(Apple.CloudKit.Failure.init) }
                )
            }
        )
    }

    public func save(
        _ record: CKRecord,
        policy: CKModifyRecordsOperation.RecordSavePolicy = .ifServerRecordUnchanged
    ) async throws(Apple.CloudKit.Failure) -> CKRecord {
        try await modify(saving: [record], deleting: [], policy: policy, atomically: true).saved(record.recordID)
    }

    public func delete(_ id: CKRecord.ID) async throws(Apple.CloudKit.Failure) {
        try await modify(saving: [], deleting: [id], policy: .ifServerRecordUnchanged, atomically: true).deleted(id)
    }
}
