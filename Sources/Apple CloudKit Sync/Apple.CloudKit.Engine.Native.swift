#if Sync && canImport(CloudKit)
    import Apple_CloudKit
    import Sync

    extension Apple.CloudKit.Engine {
        struct Native: Transport {
            private let delegate: Delegate
            private let engine: CKSyncEngine

            init(_ database: CKDatabase, state: Data?, for owner: Apple.CloudKit.Engine) throws(Apple.CloudKit.Failure) {
                delegate = Delegate(owner: owner, scope: database.databaseScope)
                let serialization = try state.map { state throws(Apple.CloudKit.Failure) in try Position.serialization(state) }
                engine = CKSyncEngine(CKSyncEngine.Configuration(database: database, stateSerialization: serialization, delegate: delegate))
            }
        }
    }

    extension Apple.CloudKit.Engine.Native {
        func pend(_ changes: Set<CKSyncEngine.PendingRecordZoneChange>, isUntracked: Bool) {
            engine.state.remove(pendingRecordZoneChanges: engine.state.pendingRecordZoneChanges.filter { !changes.contains($0) })
            engine.state.add(pendingRecordZoneChanges: Array(changes))
            engine.state.hasPendingUntrackedChanges = isUntracked
        }

        func save(_ zone: CKRecordZone) { engine.state.add(pendingDatabaseChanges: [.saveZone(zone)]) }

        func fetch(_ zones: [CKRecordZone.ID]?) async throws(Apple.CloudKit.Failure) {
            let options = CKSyncEngine.FetchChangesOptions(scope: zones.map { .zoneIDs($0) } ?? .all)
            do {
                try await engine.fetchChanges(options)
            } catch {
                throw Apple.CloudKit.Failure(error)
            }
        }

        func send() async throws(Apple.CloudKit.Failure) {
            do {
                try await engine.sendChanges()
            } catch {
                throw Apple.CloudKit.Failure(error)
            }
        }

        func cancel() async { await engine.cancelOperations() }
    }
#endif
