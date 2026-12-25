#if Sync && canImport(CloudKit)
    package import Apple_CloudKit_Sync
    package import Apple_CloudKit_Test_Support
    import Synchronization

    extension Apple.CloudKit.Memory {
        package final class Transport: Apple.CloudKit.Engine.Transport {
            private let database: Database
            private let account: Account
            private weak let engine: Apple.CloudKit.Engine?
            private let exchange: Apple.CloudKit.Memory.Exchange
            // SAFETY: the engine marks what is left from synchronous calls, which cannot wait for an actor; no await inside.
            private let state: Mutex<State>

            package init(_ database: Database, account: Account, state: Data?, for engine: Apple.CloudKit.Engine, exchange: Apple.CloudKit.Memory.Exchange) throws(Apple.CloudKit.Failure) {
                self.database = database
                self.account = account
                self.engine = engine
                self.exchange = exchange
                var first = State()
                do {
                    if let state { first.position = try JSONDecoder().decode(Position.self, from: state) }
                } catch {
                    throw Apple.CloudKit.Failure(error)
                }
                self.state = Mutex(first)
            }
        }
    }

    extension Apple.CloudKit.Memory.Transport {
        struct State: Sendable {
            var position = Apple.CloudKit.Memory.Position()
            var tracked: Set<CKSyncEngine.PendingRecordZoneChange> = []
            var isUntracked = false
            var zones: [CKRecordZone] = []
            var isBusy = false
        }

        @TaskLocal private static var isDelivering = false

        private static func check() {
            precondition(!isDelivering, "CKSyncEngine does not answer a call that its own delegate waits for.")
        }

        package func deliver(_ event: Apple.CloudKit.Engine.Event) async {
            await Self.$isDelivering.withValue(true) { await engine?.receive(event, from: database.scope) }
        }

        package func become(_ change: Apple.CloudKit.Engine.Event.Account) async {
            state.withLock { $0.position = Apple.CloudKit.Memory.Position() }
            await deliver(.account(change))
        }

        package var isWaiting: Bool { state.withLock { $0.isUntracked || !$0.tracked.isEmpty } }
    }

    extension Apple.CloudKit.Memory.Transport {
        package func pend(_ changes: Set<CKSyncEngine.PendingRecordZoneChange>, isUntracked: Bool) {
            let starts = state.withLock { state in
                state.tracked = changes
                state.isUntracked = isUntracked
                guard exchange == .scheduled, isUntracked, !state.isBusy else { return false }
                state.isBusy = true
                return true
            }
            guard starts else { return }
            Self.$isDelivering.withValue(false) {
                _ = Task { [weak self] in
                    while let self, await turn() {}
                }
            }
        }

        private func turn() async -> Bool {
            do throws(Apple.CloudKit.Failure) {
                try await send()
                try await fetch(nil)
            } catch {
                await engine?.surface(error)
                state.withLock { $0.isBusy = false }
                return false
            }
            let isAvailable = await account.status == .available
            return state.withLock { state in
                state.isBusy = isAvailable && state.isUntracked
                return state.isBusy
            }
        }

        package func save(_ zone: CKRecordZone) {
            state.withLock { state in
                if !state.zones.contains(where: { $0.zoneID == zone.zoneID }) { state.zones.append(zone) }
            }
        }

        package func fetch(_ zones: [CKRecordZone.ID]?) async throws(Apple.CloudKit.Failure) {
            Self.check()
            guard await account.status == .available else { return }
            await deliver(.begins(.fetching))
            let last = state.withLock { $0.position }
            let changes: Apple.CloudKit.Memory.Changes
            do throws(Apple.CloudKit.Failure) {
                changes = try await database.changes(after: last, in: zones)
            } catch {
                await deliver(.ends(.fetching))
                throw error
            }
            if !changes.lost.isEmpty { await deliver(.lost(changes.lost)) }
            if !changes.records.isEmpty || !changes.deleted.isEmpty {
                await deliver(.fetched(changes.records, deleted: changes.deleted.map { Apple.CloudKit.Engine.Event.Deletion(id: $0.key, type: $0.value) }))
            }
            state.withLock { $0.position = changes.position }
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            do {
                await deliver(.state(try encoder.encode(changes.position)))
            } catch {
                throw Apple.CloudKit.Failure(error)
            }
            await deliver(.ends(.fetching))
        }

        package func send() async throws(Apple.CloudKit.Failure) {
            Self.check()
            guard await account.status == .available else { return }
            await deliver(.begins(.sending))
            do throws(Apple.CloudKit.Failure) {
                try await sendZones()
                while isWaiting, let batch = await batch() { try await send(batch) }
            } catch {
                await deliver(.ends(.sending))
                throw error
            }
            await deliver(.ends(.sending))
        }

        package func cancel() async {}

        private func sendZones() async throws(Apple.CloudKit.Failure) {
            let zones = state.withLock { state in
                defer { state.zones = [] }
                return state.zones
            }
            guard !zones.isEmpty else { return }
            _ = try await database.answers.zones.modify(saving: zones, deleting: [])
        }

        private func batch() async -> CKSyncEngine.RecordZoneChangeBatch? {
            await Self.$isDelivering.withValue(true) { await engine?.batch(for: database.scope) }
        }

        private func send(_ batch: CKSyncEngine.RecordZoneChangeBatch) async throws(Apple.CloudKit.Failure) {
            let outcome = try await database.answers.records.modify(
                saving: batch.recordsToSave,
                deleting: batch.recordIDsToDelete,
                policy: .ifServerRecordUnchanged,
                atomically: batch.atomicByZone
            )
            var (saved, refused, deleted, kept): ([CKRecord], [CKRecord.ID: CKError], [CKRecord.ID], [CKRecord.ID: CKError]) = ([], [:], [], [:])
            for (id, result) in outcome.saved {
                switch result {
                case .success(let record): saved.append(record)
                case .failure(let failure): refused[id] = failure.refusal
                }
            }
            for (id, result) in outcome.deleted {
                switch result {
                case .success: deleted.append(id)
                case .failure(let failure): kept[id] = failure.refusal
                }
            }
            await deliver(.sent(Apple.CloudKit.Engine.Event.Sent(saved: saved, refused: refused, deleted: deleted, kept: kept)))
        }
    }

    extension Apple.CloudKit.Failure {
        fileprivate var refusal: CKError {
            guard case .refused(let refusal) = self else { return CKError(.internalError) }
            return refusal
        }
    }
#endif
