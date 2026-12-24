#if canImport(CloudKit)
    import Apple_CloudKit
    import Apple_CloudKit_Test_Support
    import Clock_Concurrency
    import Testing
    import Throttle

    @MainActor
    @Suite
    struct `Apple.CloudKit+Retry Tests` {
        actor Refusals {
            private var left: [CKError]

            private(set) var calls = 0

            init(_ refusals: [CKError]) { self.left = refusals }

            func answer() throws(Apple.CloudKit.Failure) -> CKAccountStatus {
                calls += 1
                guard !left.isEmpty else { return .available }
                throw .refused(left.removeFirst())
            }
        }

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

        func cloud(
            _ refusals: Refusals,
            clock: some Clock.`Protocol`<Duration>,
            limit: Cardinal = 5
        ) throws -> Apple.CloudKit {
            let cloud = Apple.CloudKit.Memory().cloud
            return Apple.CloudKit(
                account: Apple.CloudKit.Account(
                    status: { _ throws(Apple.CloudKit.Failure) in try await refusals.answer() },
                    user: { _ throws(Apple.CloudKit.Failure) in try await cloud.account.user() }
                ),
                public: cloud.public,
                private: cloud.private,
                shared: cloud.shared,
                shares: cloud.shares
            )
            .retrying(limit: limit, backoff: try Throttle.Backoff(first: .seconds(1), ceiling: .seconds(60)), clock: clock)
        }

        @Test
        func `a limited request waits for the time the error gives`() async throws {
            let clock = Clock.Test()
            let (deadlines, sleeps) = AsyncStream.makeStream(of: Clock.Test.Instant.self)
            var waits = deadlines.makeAsyncIterator()
            let refusals = Refusals([CKError(.requestRateLimited, userInfo: [CKErrorRetryAfterKey: 7.0])])
            let cloud = try cloud(refusals, clock: Sleeps(clock: clock, deadlines: sleeps))
            let status = Task { try await cloud.account.status() }
            _ = await waits.next()
            await clock.advance(by: .seconds(6))
            #expect(await refusals.calls == 1)
            await clock.advance(by: .seconds(1))
            #expect(try await status.value == .available)
            #expect(await refusals.calls == 2)
        }

        @Test
        func `without a time the wait doubles`() async throws {
            let clock = Clock.Test()
            let (deadlines, sleeps) = AsyncStream.makeStream(of: Clock.Test.Instant.self)
            var waits = deadlines.makeAsyncIterator()
            let refusals = Refusals([CKError(.serviceUnavailable), CKError(.serviceUnavailable)])
            let cloud = try cloud(refusals, clock: Sleeps(clock: clock, deadlines: sleeps))
            let status = Task { try await cloud.account.status() }
            _ = await waits.next()
            await clock.advance(by: .seconds(1))
            _ = await waits.next()
            #expect(await refusals.calls == 2)
            await clock.advance(by: .seconds(1))
            #expect(await refusals.calls == 2)
            await clock.advance(by: .seconds(1))
            #expect(try await status.value == .available)
        }

        @Test
        func `the tries are bounded and the last refusal is thrown`() async throws {
            let refusals = Refusals(Array(repeating: CKError(.serviceUnavailable), count: 9))
            let clock = Clock.Test()
            let (deadlines, sleeps) = AsyncStream.makeStream(of: Clock.Test.Instant.self)
            var waits = deadlines.makeAsyncIterator()
            let cloud = try cloud(refusals, clock: Sleeps(clock: clock, deadlines: sleeps), limit: 2)
            let status = Task { await code { () async throws(Apple.CloudKit.Failure) in _ = try await cloud.account.status() } }
            for _ in 1...2 {
                let deadline = await waits.next()
                await clock.advance(to: try #require(deadline))
            }
            #expect(await status.value == .serviceUnavailable)
            #expect(await refusals.calls == 3)
        }

        @Test
        func `another refusal and a wait past the ceiling are thrown at once`() async throws {
            for refusal in [CKError(.quotaExceeded), CKError(.requestRateLimited, userInfo: [CKErrorRetryAfterKey: 61.0])] {
                let refusals = Refusals([refusal])
                let cloud = try cloud(refusals, clock: Clock.Test())
                #expect(await code { () async throws(Apple.CloudKit.Failure) in _ = try await cloud.account.status() } == refusal.code)
                #expect(await refusals.calls == 1)
            }
        }

        @Test
        func `a cancelled wait is interrupted`() async throws {
            let clock = Clock.Test()
            let (deadlines, sleeps) = AsyncStream.makeStream(of: Clock.Test.Instant.self)
            var waits = deadlines.makeAsyncIterator()
            let refusals = Refusals([CKError(.serviceUnavailable)])
            let cloud = try cloud(refusals, clock: Sleeps(clock: clock, deadlines: sleeps))
            let status = Task { try await cloud.account.status() }
            _ = await waits.next()
            status.cancel()
            guard case .failure(let error) = await status.result, case .interrupted? = error as? Apple.CloudKit.Failure
            else {
                Issue.record("not interrupted")
                return
            }
        }

        @Test
        func `every other call passes through`() async throws {
            let cloud = try cloud(Refusals([]), clock: Clock.Test())
            let zone = CKRecordZone(zoneName: "zone")
            _ = try await cloud.private.zones.save(zone)
            let root = CKRecord.example("1", in: zone.zoneID)
            let share = CKShare(rootRecord: root, shareID: CKRecord.ID(recordName: "share", zoneID: zone.zoneID))
            #expect(try await cloud.private.records.save([share, root]) == [:])
            #expect(try await cloud.private.records.find(root.recordID).recordID == root.recordID)
            #expect(try await cloud.private.records.list([root.recordID], keys: nil).count == 1)
            let metadata = try await cloud.shares.metadata(.share(share), withRoot: true)
            #expect(try await cloud.shares.accept(metadata).recordID == share.recordID)
            #expect(try await cloud.account.user().recordName.isEmpty == false)
        }
    }
#endif
