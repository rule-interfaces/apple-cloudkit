#if Sync && SQLite && canImport(CloudKit)
    import Apple_CloudKit_Sync

    enum Wire {
        static func text(_ value: Any?) -> String {
            switch value {
            case let value as String: "text \(value)"
            case let value as Date: "date \(value.timeIntervalSince1970)"
            case let value as Data: "data \(value.map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined())"
            case let value as CKAsset: "asset \(value.fileURL.map(contents(of:)) ?? "none")"

            case let value as NSNumber:
                CFGetTypeID(value) == CFBooleanGetTypeID() ? "boolean \(value.boolValue)" : CFNumberIsFloatType(value) ? "real \(value)" : "integer \(value)"

            default: "none"
            }
        }

        private static func contents(of url: URL) -> String {
            switch Result(catching: { try Data(contentsOf: url) }) {
            case .success(let data): String(decoding: data, as: UTF8.self)
            case .failure: "none"
            }
        }

        static func lines(_ records: [CKRecord]) -> [String: [String: String]] {
            var wire: [String: [String: String]] = [:]
            for record in records where !(record is CKShare) {
                var lines = ["type": record.recordType, "zone": record.recordID.zoneID.zoneName, "parent": record.parent?.recordID.recordName ?? "none"]
                for key in record.encryptedValues.allKeys() { lines["encrypted \(key)"] = text(record.encryptedValues[key]) }
                for key in record.allKeys() where record[key] is CKAsset { lines["plain \(key)"] = text(record[key]) }
                wire[record.recordID.recordName] = lines
            }
            return wire
        }
    }
#endif
