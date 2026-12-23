#if canImport(CloudKit)
    import Cardinal
    import Clock_Concurrency
    import CloudKit
    import Throttle

    extension Apple.CloudKit {
        struct Retry<Timer: Clock.`Protocol`>: Sendable where Timer.Duration == Swift.Duration {
            let limit: Cardinal

            let backoff: Throttle.Backoff

            let clock: Timer
        }
    }

    extension Apple.CloudKit.Retry {
        func delay(after strikes: Cardinal, _ failure: Apple.CloudKit.Failure) -> Swift.Duration? {
            guard strikes <= limit, case .refused(let refusal) = failure else { return nil }
            switch refusal.code {
            case .requestRateLimited, .serviceUnavailable:
                guard let seconds = refusal.retryAfterSeconds else { return backoff.delay(after: strikes) }
                let asked = Swift.Duration.seconds(seconds)
                return asked > backoff.ceiling ? nil : asked

            default:
                return nil
            }
        }

        func callAsFunction<Value>(
            _ call: () async throws(Apple.CloudKit.Failure) -> Value
        ) async throws(Apple.CloudKit.Failure) -> Value {
            var strikes = Cardinal.zero
            while true {
                do throws(Apple.CloudKit.Failure) {
                    return try await call()
                } catch {
                    strikes += .one
                    guard let delay = delay(after: strikes, error) else { throw error }
                    try await Apple.CloudKit.Failure.lift { try await clock.sleep(for: delay) }
                }
            }
        }
    }
#endif
