#if canImport(CloudKit)
    import Apple_CloudKit

    extension Apple.CloudKit.Memory {
        struct Version: Sendable {
            let tag: Int

            let record: CKRecord

            let assets: [CKRecord.FieldKey: Data]

            init(_ record: CKRecord, tag: Int, assets: [CKRecord.FieldKey: Data]) {
                let copy = record.copied
                copy[CKRecord.tagKey] = tag
                copy[CKRecord.fetchedKey] = nil
                self.tag = tag
                self.record = copy
                self.assets = assets
            }
        }
    }

    extension Apple.CloudKit.Memory.Version {
        func fetched(
            _ keys: [CKRecord.FieldKey]? = nil,
            files: Apple.CloudKit.Memory.Files
        ) throws(Apple.CloudKit.Failure) -> CKRecord {
            let copy = record.copied
            for (key, data) in assets where keys?.contains(key) ?? true {
                copy[key] = CKAsset(fileURL: try files.keep(data))
            }
            guard let keys else { return copy }
            for key in copy.fields where !keys.contains(key) { copy[key] = nil }
            for key in copy.encryptedValues.allKeys() where !keys.contains(key) { copy.encryptedValues[key] = nil }
            copy[CKRecord.fetchedKey] = keys
            return copy
        }

        func merging(
            _ sent: CKRecord,
            assets loaded: [CKRecord.FieldKey: Data],
            since base: Self?,
            overwrites: Bool,
            tag: Int
        ) -> Self {
            let merged = record.share != nil && sent.share == nil ? record.copied : sent.copied
            var assets = self.assets
            for key in Set(record.fields).union(sent.fields) {
                let isRemoved = sent[key] == nil && base?.record[key] != nil && sent.isFetched(key)
                let isSent = sent[key] != nil
                let isSame =
                    if let data = loaded[key] { data == base?.assets[key] } else { sent[key].isSame(as: base?.record[key]) }
                let isTaken = isRemoved || isSent && (overwrites || !isSame)
                merged[key] = isTaken ? sent[key] : record[key]
                if isTaken { assets[key] = loaded[key] }
            }
            for key in Set(record.encryptedValues.allKeys()).union(sent.encryptedValues.allKeys()) {
                let value = sent.encryptedValues[key]
                let before = base?.record.encryptedValues[key]
                let isRemoved = value == nil && before != nil && sent.isFetched(key)
                let isTaken = isRemoved || value != nil && (overwrites || !value.isSame(as: before))
                merged.encryptedValues[key] = isTaken ? value : record.encryptedValues[key]
            }
            let isMoved = base == nil || overwrites || sent.parent?.recordID != base?.record.parent?.recordID
            merged.parent = isMoved ? sent.parent : record.parent
            return Self(merged, tag: tag, assets: assets)
        }
    }
#endif
