#if Sync && canImport(CloudKit)
    import Apple_CloudKit
    import Sync

    extension Apple.CloudKit.Engine {
        final class Delegate: CKSyncEngineDelegate {
            private weak let owner: Apple.CloudKit.Engine?
            private let scope: CKDatabase.Scope

            init(owner: Apple.CloudKit.Engine, scope: CKDatabase.Scope) {
                self.owner = owner
                self.scope = scope
            }
        }
    }

    extension Apple.CloudKit.Engine.Delegate {
        func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
            do throws(Apple.CloudKit.Failure) {
                guard let event = try Apple.CloudKit.Engine.Event(event) else { return }
                await owner?.receive(event, from: scope)
            } catch {
                await owner?.surface(error)
            }
        }

        func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
            let wanted = context.options.scope
            return await owner?.batch(for: scope) { wanted.contains($0) }
        }
    }
#endif
