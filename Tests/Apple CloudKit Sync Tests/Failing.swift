#if Sync && SQLite && canImport(CloudKit)
    import Apple_CloudKit_Sync
    import Synchronization

    final class Failing: Sendable {
        private let inner: Sync.Store

        // SAFETY: a counter read and lowered in one synchronous step; no await inside.
        private let left = Mutex(0)

        init(_ inner: Sync.Store) {
            self.inner = inner
        }
    }

    extension Failing {
        func fail(_ count: Int) { left.withLock { $0 = count } }

        private func check() throws(Sync.Unavailable) {
            let isFailing = left.withLock { left in
                defer { left = max(0, left - 1) }
                return left > 0
            }
            if isFailing { throw Sync.Unavailable(reason: "the write failed") }
        }

        var store: Sync.Store {
            Sync.Store(
                changes: { input throws(Sync.Unavailable) in try await self.inner.changes(limit: input.limit) },
                apply: { input throws(Sync.Unavailable) in
                    try self.check()
                    try await self.inner.apply(input.batch)
                },
                settle: { input throws(Sync.Unavailable) in try await self.inner.settle(input.outcomes) },
                account: { input throws(Sync.Unavailable) in try await self.inner.account(input.account) },
                position: { _ throws(Sync.Unavailable) in try await self.inner.position() }
            )
        }
    }
#endif
