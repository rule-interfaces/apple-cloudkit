#if Sync && canImport(CloudKit)
    public import Apple_CloudKit_Sync
    public import Apple_CloudKit_Test_Support

    extension Apple.CloudKit.Engine {
        public init(
            _ memory: Apple.CloudKit.Memory,
            cloud: Apple.CloudKit? = nil,
            store: Sync.Store,
            rules: Sync.Rules,
            leaving: Sync.Account.Rows = .removed,
            exchange: Apple.CloudKit.Memory.Exchange = .requested,
            edits: @escaping @Sendable () -> AsyncStream<Void> = { AsyncStream { $0.finish() } }
        ) {
            self.init(
                container: memory.container,
                cloud: cloud ?? memory.cloud,
                store: store,
                rules: rules,
                leaving: leaving,
                edits: edits,
                open: { scope, state, engine throws(Apple.CloudKit.Failure) in
                    try Apple.CloudKit.Memory.Transport(
                        scope == .shared ? memory.shared : memory.private,
                        account: memory.account,
                        state: state,
                        for: engine,
                        exchange: exchange
                    )
                }
            )
        }
    }
#endif
