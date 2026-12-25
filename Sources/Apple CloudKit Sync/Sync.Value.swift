#if Sync && canImport(CloudKit)
    import Apple_CloudKit
    import Sync
    import Time_Foundation_Integration

    extension Sync.Value {
        init?(_ value: some __CKRecordObjCValue) {
            if let text = value as? String {
                self = .text(text)
            } else if let date = value as? Date {
                guard let instant = Self.instant(date) else { return nil }
                self = .instant(instant)
            } else if let number = value as? NSNumber {
                self =
                    if CFGetTypeID(number) == CFBooleanGetTypeID() {
                        .boolean(number.boolValue)
                    } else if CFNumberIsFloatType(number) {
                        .real(number.doubleValue)
                    } else {
                        .integer(number.int64Value)
                    }
            } else {
                return nil
            }
        }

        private static func instant(_ date: Date) -> Time.Instant? {
            do throws(Time.Instant.Error) {
                return try Time.Instant(date)
            } catch {
                return nil
            }
        }
    }
#endif
