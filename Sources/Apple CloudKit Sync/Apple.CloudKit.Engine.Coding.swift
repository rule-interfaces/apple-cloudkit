#if Sync && canImport(CloudKit)
    import Apple_CloudKit
    import NIST_FIPS_180
    package import Sync
    import Time_Foundation_Integration

    extension Apple.CloudKit.Engine {
        package struct Coding: Sendable {
            let rules: Sync.Rules
            let assets: Assets

            package init(rules: Sync.Rules, assets: Assets = Assets()) {
                self.rules = rules
                self.assets = assets
            }
        }
    }

    extension Apple.CloudKit.Engine.Coding {
        package func record(_ served: CKRecord) -> Sync.Record? {
            let id = Sync.Record.ID(served.recordID)
            guard id.name.kind != nil, served.stamp != nil else { return nil }
            let kind = Sync.Record.Kind(_unchecked: served.recordType)
            var fields: [Sync.Field.Key: Sync.Field] = [:]
            for column in served.columns { fields[Sync.Field.Key(_unchecked: column)] = field(column, of: served) }
            return Sync.Record(
                name: id.name,
                kind: kind,
                place: place(of: served, kind, id.zone, fields),
                fields: fields,
                version: served.isConfirmed ? Sync.Record.Version(bytes: served.archive) : nil
            )
        }

        private func place(
            of served: CKRecord,
            _ kind: Sync.Record.Kind,
            _ zone: Sync.Zone,
            _ fields: [Sync.Field.Key: Sync.Field]
        ) -> Sync.Record.Place {
            guard rules.isChild(kind), let above = rules.parents[kind], let link = rules.links[kind] else { return Sync.Record.Place(root: zone) }
            let named: String? =
                switch fields[link]?.value {
                case .text(let key)?: key
                case .integer(let key)?: String(key)
                default: nil
                }
            let parent = served.parent?.recordID.recordName ?? named.map { "\($0):\(above.underlying)" }
            return Sync.Record.Place(
                zone: zone,
                parent: parent.map { Sync.Record.Name(_unchecked: $0) },
                chosen: fields[link]?.edited ?? Time.Instant(stamp: 0)
            )
        }

        private func field(_ column: String, of served: CKRecord) -> Sync.Field? {
            let edited = Time.Instant(stamp: served.stamp(of: column) ?? -1)
            if let asset = served[column] as? CKAsset {
                let bytes = assets.read(asset)
                let digest = served.digest(of: column).map { NIST.FIPS.`180`.Digest(bytes: [Byte](bitPatterns: $0)) }
                switch (bytes, digest) {
                case (let bytes?, let digest?): return Sync.Field(.asset(Sync.Asset(digest: digest, content: .read(bytes))), edited: edited)
                case (let bytes?, nil): return Sync.Field(.asset(Sync.Asset(bytes)), edited: edited)
                case (nil, let digest?): return Sync.Field(.asset(Sync.Asset(digest: digest, content: .unread(last: nil))), edited: edited)
                case (nil, nil): return nil
                }
            }
            guard let found = served.encryptedValues[column] else { return Sync.Field(nil, edited: edited) }
            return Sync.Value(found).map { Sync.Field($0, edited: edited) }
        }
    }

    extension Apple.CloudKit.Engine.Coding {
        package func native(_ record: Sync.Record) throws(Apple.CloudKit.Failure) -> CKRecord {
            let native = base(of: record) ?? CKRecord(recordType: record.kind.underlying, recordID: record.id.native)
            let parent = record.place.parent.map { CKRecord.ID(recordName: $0.underlying, zoneID: native.recordID.zoneID) }
            if native.parent?.recordID != parent { native.parent = parent.map { CKRecord.Reference(recordID: $0, action: .none) } }
            for (key, field) in record.fields {
                let (column, edited) = (key.underlying, field.edited.stamp)
                let last = native.stamp(of: column) ?? (native.encryptedValues[column] == nil && native[column] == nil ? nil : -1)
                if let last, last >= edited { continue }
                guard try set(field.value, for: column, in: native) else { continue }
                native.mark(column, edited)
            }
            native.mark(record.edited.stamp)
            return native
        }

        private func base(of record: Sync.Record) -> CKRecord? {
            guard let version = record.version else { return nil }
            do throws(Sync.Unavailable) {
                let base = try CKRecord.unarchived(version.bytes)
                return base.recordID == record.id.native && base.recordType == record.kind.underlying ? base : nil
            } catch {
                return nil
            }
        }

        private func set(_ value: Sync.Value?, for column: String, in native: CKRecord) throws(Apple.CloudKit.Failure) -> Bool {
            switch value {
            case nil:
                if native.encryptedValues[column] != nil { native.encryptedValues[column] = nil }
                if native[column] != nil { native[column] = nil }

            case .asset(let asset)?:
                guard case .read(let bytes) = asset.content else { return false }
                native[column] = try assets.write(asset, bytes)
                native.set(Data(asset.digest.bytes.map(\.bitPattern)), of: column)

            case .boolean(let value)?: native.encryptedValues[column] = value
            case .instant(let value)?: native.encryptedValues[column] = Date(value)
            case .integer(let value)?: native.encryptedValues[column] = value
            case .real(let value)?: native.encryptedValues[column] = value
            case .text(let value)?: native.encryptedValues[column] = value
            }
            return true
        }
    }
#endif
