public import CloudKit
public import Interface

extension Apple.CloudKit {
    @Interface
    public struct Zones: Zones.Interface, Sendable {
        public protocol Interface {
            func modify(
                saving zones: [CKRecordZone],
                deleting ids: [CKRecordZone.ID]
            ) async throws(Apple.CloudKit.Failure) -> Apple.CloudKit.Outcome<CKRecordZone.ID, CKRecordZone>
        }
    }
}

extension Apple.CloudKit.Zones {
    public static func database(_ database: CKDatabase) -> Self {
        Self(
            modify: { input throws(Apple.CloudKit.Failure) in
                let results = try await Apple.CloudKit.Failure.lift {
                    try await database.modifyRecordZones(saving: input.zones, deleting: input.ids)
                }
                return Apple.CloudKit.Outcome(
                    saved: results.saveResults.mapValues { $0.mapError(Apple.CloudKit.Failure.init) },
                    deleted: results.deleteResults.mapValues { $0.mapError(Apple.CloudKit.Failure.init) }
                )
            }
        )
    }

    public func save(_ zone: CKRecordZone) async throws(Apple.CloudKit.Failure) -> CKRecordZone {
        try await modify(saving: [zone], deleting: []).saved(zone.zoneID)
    }

    public func delete(_ id: CKRecordZone.ID) async throws(Apple.CloudKit.Failure) {
        try await modify(saving: [], deleting: [id]).deleted(id)
    }
}
