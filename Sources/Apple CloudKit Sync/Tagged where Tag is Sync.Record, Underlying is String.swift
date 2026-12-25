#if Sync && canImport(CloudKit)
    import Apple_CloudKit
    import Sync

    extension Tagged where Tag == Sync.Record, Underlying == String {
        var kind: Sync.Record.Kind? { underlying.lastIndex(of: ":").map { Sync.Record.Kind(_unchecked: String(underlying[underlying.index(after: $0)...])) } }
    }
#endif
