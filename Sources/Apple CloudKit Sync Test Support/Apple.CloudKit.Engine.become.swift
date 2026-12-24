#if Sync && canImport(CloudKit)
    public import Apple_CloudKit_Sync
    public import Apple_CloudKit_Test_Support

    extension Apple.CloudKit.Engine {
        public func signIn(to memory: Apple.CloudKit.Memory) async {
            await memory.account.become(.available)
            await become(.signedIn(CKRecord.ID(recordName: "_user")))
        }

        public func signOut(of memory: Apple.CloudKit.Memory) async {
            await memory.account.become(.noAccount)
            await become(.signedOut(CKRecord.ID(recordName: "_user")))
        }

        private func become(_ change: Event.Account) async {
            for transport in transports.values { await (transport as? Apple.CloudKit.Memory.Transport)?.become(change) }
        }
    }
#endif
