#if canImport(CloudKit)
    import Apple_CloudKit

    extension CKRecord {
        static func example(
            _ name: String,
            type: String = "A",
            in zone: CKRecordZone.ID = .default,
            under parent: CKRecord? = nil,
            title: String? = nil
        ) -> CKRecord {
            let record = CKRecord(recordType: type, recordID: CKRecord.ID(recordName: name, zoneID: zone))
            record.parent = parent.map { CKRecord.Reference(record: $0, action: .none) }
            if let title { record["title"] = title }
            return record
        }

        var title: String? { self["title"] as? String }
    }

    extension Apple.CloudKit.Records {
        func save(_ records: [CKRecord], isAtomic: Bool = true) async throws(Apple.CloudKit.Failure) -> [String: CKError.Code] {
            try await modify(saving: records, deleting: [], policy: .ifServerRecordUnchanged, atomically: isAtomic).refusals
        }

        func delete(_ ids: [CKRecord.ID]) async throws(Apple.CloudKit.Failure) -> [String: CKError.Code] {
            try await modify(saving: [], deleting: ids, policy: .ifServerRecordUnchanged, atomically: true).refusals
        }
    }

    extension Apple.CloudKit.Outcome where ID == CKRecord.ID {
        var refusals: [String: CKError.Code] {
            var codes: [String: CKError.Code] = [:]
            for (id, result) in saved { if case .failure(let failure) = result { codes[id.recordName] = failure.code } }
            for (id, result) in deleted { if case .failure(let failure) = result { codes[id.recordName] = failure.code } }
            return codes
        }
    }

    func code(_ body: () async throws(Apple.CloudKit.Failure) -> Void) async -> CKError.Code? {
        do throws(Apple.CloudKit.Failure) {
            try await body()
            return nil
        } catch {
            return error.code
        }
    }
#endif
