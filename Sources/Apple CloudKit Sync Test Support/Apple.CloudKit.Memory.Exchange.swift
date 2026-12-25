#if Sync && canImport(CloudKit)
    public import Apple_CloudKit_Test_Support

    extension Apple.CloudKit.Memory {
        @frozen public enum Exchange: Sendable {
            case requested
            case scheduled
        }
    }
#endif
