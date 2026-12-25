#if Sync && canImport(CloudKit)
    import Apple_CloudKit

    extension Apple.CloudKit.Engine.Event {
        package enum Activity: Hashable, Sendable {
            case fetching
            case sending
        }
    }
#endif
