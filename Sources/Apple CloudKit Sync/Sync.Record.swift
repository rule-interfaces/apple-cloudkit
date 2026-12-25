#if Sync && canImport(CloudKit)
    import Apple_CloudKit
    import Sync

    extension Sync.Record {
        func reading(_ files: [String: [Byte]]) -> Self {
            let fields = Dictionary(
                uniqueKeysWithValues: self.fields.map { key, field in
                    guard case .asset? = field.value, let bytes = files[key.underlying] else { return (key, field) }
                    return (key, Sync.Field(.asset(Sync.Asset(bytes)), edited: field.edited))
                }
            )
            return Self(name: name, kind: kind, place: place, fields: fields, version: version)
        }
    }
#endif
