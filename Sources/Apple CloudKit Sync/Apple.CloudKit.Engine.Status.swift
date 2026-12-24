#if Sync && canImport(CloudKit)
    public import Apple_CloudKit

    extension Apple.CloudKit.Engine {
        public struct Status: Sendable {
            public internal(set) var isRunning = false
            public internal(set) var isFetching = false
            public internal(set) var isSending = false
            public internal(set) var exceeded: Set<CKDatabase.Scope> = []
            public internal(set) var failure: Apple.CloudKit.Failure?
        }
    }
#endif
