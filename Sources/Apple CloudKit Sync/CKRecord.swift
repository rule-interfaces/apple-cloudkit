#if Sync && canImport(CloudKit)
    import Apple_CloudKit
    package import Sync

    extension CKRecord {
        private static let prefix = "rulecodes_icloud_userModificationTime"

        private static let earlier = "swiftsqlite_icloud_userModificationTime"

        private static let suffix = "_hash"

        static let tag = "_recordChangeTag"

        var isConfirmed: Bool { recordChangeTag != nil || self[Self.tag] != nil }

        var stamp: Int64? { stamp("") }

        func stamp(of field: FieldKey) -> Int64? { stamp("_\(field)") }

        private func stamp(_ ending: String) -> Int64? {
            encryptedValues[Self.prefix + ending] as? Int64 ?? encryptedValues[Self.earlier + ending] as? Int64
        }

        func mark(_ stamp: Int64) { encryptedValues[Self.prefix] = Swift.max(self.stamp ?? stamp, stamp) }

        func mark(_ field: FieldKey, _ stamp: Int64) { encryptedValues["\(Self.prefix)_\(field)"] = stamp }

        func digest(of field: FieldKey) -> Data? { encryptedValues[field + Self.suffix] as? Data }

        func set(_ digest: Data, of field: FieldKey) { encryptedValues[field + Self.suffix] = digest }

        var columns: Set<FieldKey> {
            let encrypted = encryptedValues.allKeys()
            var columns = Set(allKeys().filter { self[$0] is CKAsset })
            for key in encrypted {
                if let field = [Self.prefix, Self.earlier].compactMap({ Self.field(of: key, after: $0) }).first {
                    if !field.isEmpty { columns.insert(field) }
                } else if !key.hasSuffix(Self.suffix) {
                    columns.insert(key)
                }
            }
            return columns
        }

        private static func field(of key: FieldKey, after prefix: String) -> FieldKey? {
            if key == prefix { return "" }
            return key.hasPrefix("\(prefix)_") ? FieldKey(key.dropFirst(prefix.count + 1)) : nil
        }
    }

    extension CKRecord {
        package var archive: [Byte] {
            let archiver = NSKeyedArchiver(requiringSecureCoding: true)
            encode(with: archiver)
            return [Byte](bitPatterns: archiver.encodedData)
        }

        package static func unarchived(_ bytes: [Byte]) throws(Sync.Unavailable) -> Self {
            do {
                let coder = try NSKeyedUnarchiver(forReadingFrom: Data(bytes.map(\.bitPattern)))
                coder.requiresSecureCoding = true
                if let record = Self(coder: coder) { return record }
            } catch {
                throw Sync.Unavailable(reason: "\(bytes.count) bytes hold no record: \(error)")
            }
            throw Sync.Unavailable(reason: "\(bytes.count) bytes hold no record")
        }
    }
#endif
