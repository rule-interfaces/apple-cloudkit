#if canImport(CloudKit)
    public import Cardinal
    public import Clock_Concurrency
    public import CloudKit
    public import Interface
    public import Throttle

    extension Apple {
        @Interface
        public struct CloudKit: CloudKit.Interface, Sendable {
            public protocol Interface {
                var account: Apple.CloudKit.Account { get }
                var `public`: Apple.CloudKit.Database { get }
                var `private`: Apple.CloudKit.Database { get }
                var shared: Apple.CloudKit.Database { get }
                var shares: Apple.CloudKit.Shares { get }
            }
        }
    }

    extension Apple.CloudKit {
        public static func container(_ container: CKContainer) -> Self {
            Self(
                account: .container(container),
                public: .database(container.publicCloudDatabase),
                private: .database(container.privateCloudDatabase),
                shared: .database(container.sharedCloudDatabase),
                shares: .container(container)
            )
        }

        public func database(holding zone: CKRecordZone.ID) -> Apple.CloudKit.Database {
            zone.ownerName == CKCurrentUserDefaultName ? `private` : shared
        }
    }

    extension Apple.CloudKit {
        public func retrying<Timer: Clock.`Protocol`>(
            limit: Cardinal,
            backoff: Throttle.Backoff,
            clock: Timer
        ) -> Self where Timer.Duration == Swift.Duration {
            let retry = Retry(limit: limit, backoff: backoff, clock: clock)
            return Self(
                account: account.retrying(retry),
                public: `public`.retrying(retry),
                private: `private`.retrying(retry),
                shared: shared.retrying(retry),
                shares: shares.retrying(retry)
            )
        }
    }
#endif
