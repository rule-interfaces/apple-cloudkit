#if Sync && canImport(CloudKit)
    import Apple_CloudKit
    public import Sync

    extension Sync.Archive {
        public static var cloudKit: Self {
            Self(
                record: { input throws(Sync.Unavailable) in
                    let record = try CKRecord.unarchived(input.archive)
                    guard let assets = input.assets else { return Apple.CloudKit.Engine.Coding(rules: input.rules).record(record) }
                    let files: [String: Data]
                    do {
                        files = try PropertyListDecoder().decode([String: Data].self, from: Data(assets.map(\.bitPattern)))
                    } catch {
                        throw Sync.Unavailable(reason: "\(error)")
                    }
                    return Apple.CloudKit.Engine.Coding(rules: input.rules).record(record)?.reading(files.mapValues { [Byte](bitPatterns: $0) })
                },
                share: { input throws(Sync.Unavailable) in
                    Sync.Share(root: input.root, access: try CKShare.unarchived(input.archive).access, data: input.archive)
                },
                position: { input throws(Sync.Unavailable) in
                    var position = Apple.CloudKit.Engine.Position()
                    do throws(Apple.CloudKit.Failure) {
                        for (scope, state) in input.states {
                            guard let scope = Int(scope).flatMap(CKDatabase.Scope.init(rawValue:)), scope != .public else { continue }
                            let serialization = try Apple.CloudKit.Engine.Position.serialization(Data(state.utf8))
                            position[scope] = try Apple.CloudKit.Engine.Position.data(of: serialization)
                        }
                        return try position.position()
                    } catch {
                        throw Sync.Unavailable(reason: "\(error)")
                    }
                },
                zone: { input throws(Sync.Unavailable) in Sync.Zone(CKRecordZone.ID(zoneName: input.name, ownerName: input.owner)) }
            )
        }
    }

    extension Sync.Record {
        fileprivate func reading(_ files: [String: [Byte]]) -> Self {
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
