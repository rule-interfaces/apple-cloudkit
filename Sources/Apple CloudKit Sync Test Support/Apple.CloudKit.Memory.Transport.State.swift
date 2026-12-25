#if Sync && canImport(CloudKit)
    import Apple_CloudKit_Test_Support

    extension Apple.CloudKit.Memory.Transport {
        struct State: Sendable {
            var position = Apple.CloudKit.Memory.Position()
            var tracked: Set<CKSyncEngine.PendingRecordZoneChange> = []
            var isUntracked = false
            var zones: [CKRecordZone] = []
            var isBusy = false
        }
    }
#endif
