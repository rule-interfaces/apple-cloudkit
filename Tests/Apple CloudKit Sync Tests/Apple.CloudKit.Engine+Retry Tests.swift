#if Sync && SQLite && canImport(CloudKit)
    import Apple_CloudKit_Sync
    import Apple_CloudKit_Sync_Test_Support
    import Clock_Concurrency
    import ISO_9075_2
    import Sync_SQLite
    import Testing
    import Throttle

    @Suite(.timeLimit(.minutes(1))) struct `Apple.CloudKit.Engine+Retry Tests` {
        struct Sleeps: Clock.`Protocol` {
            let clock: Clock.Test

            let deadlines: AsyncStream<Clock.Test.Instant>.Continuation

            var now: Clock.Test.Instant { clock.now }

            nonisolated(nonsending)
                func sleep(until deadline: Clock.Test.Instant, tolerance: Duration?) async throws
            {
                deadlines.yield(deadline)
                try await clock.sleep(until: deadline, tolerance: tolerance)
            }
        }

        private func limited(_ clock: Sleeps, after seconds: Double, times: Int) async throws -> (Device, Apple.CloudKit.Engine) {
            let device = try await Device()
            try await device.run("INSERT INTO list (id, title) VALUES ('a', 'one')")
            try await device.engine.send()
            await device.engine.stop()
            let backoff = try Throttle.Backoff(first: .seconds(1), ceiling: .seconds(60))
            let cloud = device.memory.cloud.retrying(limit: Apple.CloudKit.Engine.retries, backoff: backoff, clock: clock)
            let engine = Apple.CloudKit.Engine(device.memory, cloud: cloud, store: device.sync.store, rules: device.sync.rules)
            try await engine.start()
            for _ in 0..<times { await device.memory.private.fail(CKError(.requestRateLimited, userInfo: [CKErrorRetryAfterKey: seconds])) }
            return (device, engine)
        }

        @Test func `a share that iCloud limits waits for the time the error gives`() async throws {
            let clock = Clock.Test()
            let (deadlines, sleeps) = AsyncStream.makeStream(of: Clock.Test.Instant.self)
            var waits = deadlines.makeAsyncIterator()
            let (device, engine) = try await limited(Sleeps(clock: clock, deadlines: sleeps), after: 3, times: 1)
            let share = Task { try await engine.share(device.id("a:list")) }
            _ = await waits.next()
            await clock.advance(by: .seconds(2))
            #expect(await device.memory.names() == ["a:list"])
            await clock.advance(by: .seconds(1))
            _ = try await share.value
            #expect(try await device.sync.shares().count == 1)
        }

        @Test func `a request that stays limited fails after five retries`() async throws {
            let clock = Clock.Test()
            let (deadlines, sleeps) = AsyncStream.makeStream(of: Clock.Test.Instant.self)
            var waits = deadlines.makeAsyncIterator()
            let (device, engine) = try await limited(Sleeps(clock: clock, deadlines: sleeps), after: 1, times: 7)
            let share = Task { try await engine.share(device.id("a:list")) }
            for _ in 0..<5 {
                let deadline = await waits.next()
                await clock.advance(to: try #require(deadline))
            }
            await #expect(throws: (any Swift.Error).self) { try await share.value }
            #expect(await device.memory.private.failures.count == 1)
            #expect(try await device.sync.shares().isEmpty)
        }
    }
#endif
