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

        public func sign(in memory: Apple.CloudKit.Memory) async {
            await memory.account.become(.available)
            await become(.signedIn(CKRecord.ID(recordName: "_user")))
        }

        public func sign(out memory: Apple.CloudKit.Memory) async {
            await memory.account.become(.noAccount)
            await become(.signedOut(CKRecord.ID(recordName: "_user")))
        }

        private func become(_ change: Event.Account) async {
            for transport in transports.values { await (transport as? Apple.CloudKit.Memory.Transport)?.become(change) }
        }
    }
#endif
