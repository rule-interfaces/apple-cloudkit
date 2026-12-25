#if Sync && SQLite && canImport(CloudKit)
    struct Gate: Sendable {
        private let arrivals = AsyncStream.makeStream(of: Void.self)

        private let openings = AsyncStream.makeStream(of: Void.self)
    }

    extension Gate {
        func pass() async {
            arrivals.continuation.yield()
            for await _ in openings.stream { return }
        }

        func arrival() async {
            for await _ in arrivals.stream { return }
        }

        func open() { openings.continuation.finish() }
    }
#endif
