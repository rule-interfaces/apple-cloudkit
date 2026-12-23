#if canImport(CloudKit)
    import Apple_CloudKit

    extension Apple.CloudKit.Memory {
        struct Zone: Sendable {
            var versions: [CKRecord.ID: Version] = [:]

            var history: [CKRecord.ID: [Int: Version]] = [:]
        }
    }

    extension Apple.CloudKit.Memory.Zone {
        mutating func keep(_ version: Apple.CloudKit.Memory.Version) {
            let id = version.record.recordID
            versions[id] = version
            history[id, default: [:]][version.tag] = version
        }

        func children(of id: CKRecord.ID) -> Set<CKRecord.ID> {
            Set(versions.values.filter { $0.record.parent?.recordID == id }.map(\.record.recordID))
        }
    }
#endif
