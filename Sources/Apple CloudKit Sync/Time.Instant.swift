#if Sync && canImport(CloudKit)
    import Sync

    extension Time.Instant {
        var stamp: Int64 {
            let (whole, isOver) = seconds.multipliedReportingOverflow(by: 1_000_000_000)
            guard !isOver else { return seconds < 0 ? .min : .max }
            return whole + Int64(nanoseconds)
        }

        init(stamp: Int64) { self = Time.Instant(secondsSinceUnixEpoch: 0).advanced(by: .nanoseconds(stamp)) }
    }
#endif
