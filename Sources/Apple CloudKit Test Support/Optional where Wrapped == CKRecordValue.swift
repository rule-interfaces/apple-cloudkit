#if canImport(CloudKit)
    import Apple_CloudKit

    extension Optional where Wrapped == any CKRecordValue {
        func isSame(as other: Self) -> Bool {
            switch (self, other) {
            case (nil, nil): true
            case (let value?, let other?): value.isEqual(other)
            default: false
            }
        }
    }
#endif
