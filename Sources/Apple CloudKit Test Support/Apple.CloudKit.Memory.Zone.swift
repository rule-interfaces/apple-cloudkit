#if canImport(CloudKit)
    import Apple_CloudKit

    extension Apple.CloudKit.Memory {
        struct Zone: Sendable {
            var versions: [CKRecord.ID: Version] = [:]

            var history: [CKRecord.ID: [Int: Version]] = [:]

            var deletions: [CKRecord.ID: (tag: Int, type: CKRecord.RecordType)] = [:]
        }
    }

    extension Apple.CloudKit.Memory.Zone {
        mutating func keep(_ version: Apple.CloudKit.Memory.Version) {
            let id = version.record.recordID
            versions[id] = version
            deletions[id] = nil
            history[id, default: [:]][version.tag] = version
        }

        mutating func drop(_ id: CKRecord.ID, tag: Int) {
            guard let version = versions.removeValue(forKey: id) else { return }
            deletions[id] = (tag, version.record.recordType)
        }

        func children(of id: CKRecord.ID) -> Set<CKRecord.ID> {
            Set(versions.values.filter { $0.record.parent?.recordID == id }.map(\.record.recordID))
        }
    }
#endif
