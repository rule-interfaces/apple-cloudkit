#if canImport(CloudKit)
    public import Apple_CloudKit

    extension Apple.CloudKit.Memory {
        public struct Position: Codable, Hashable, Sendable {
            var losses = 0

            private var zones: [String: Int] = [:]

            public init() {}
        }
    }

    extension Apple.CloudKit.Memory.Position {
        subscript(_ zone: CKRecordZone.ID) -> Int {
            get { zones["\(zone.ownerName)/\(zone.zoneName)"] ?? 0 }
            set { zones["\(zone.ownerName)/\(zone.zoneName)"] = newValue }
        }
    }
#endif
