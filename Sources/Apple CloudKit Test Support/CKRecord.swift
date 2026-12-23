import Apple_CloudKit

extension CKRecord {
    static let tagKey = "_recordChangeTag"

    static let fetchedKey = "_fetchedKeys"

    var tag: Int? { self[Self.tagKey] as? Int }

    var fields: [FieldKey] {
        allKeys().filter { $0 != Self.tagKey && $0 != Self.fetchedKey }
    }

    var copied: CKRecord { (copy() as? CKRecord) ?? self }

    func isFetched(_ key: FieldKey) -> Bool {
        (self[Self.fetchedKey] as? [String])?.contains(key) ?? true
    }
}
