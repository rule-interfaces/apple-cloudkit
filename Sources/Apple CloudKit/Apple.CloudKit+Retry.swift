public import Cardinal
public import Clock_Concurrency
public import Throttle

extension Apple.CloudKit {
    public func retrying<Timer: Clock.Nonsending>(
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

extension Apple.CloudKit.Account {
    func retrying<Timer>(_ retry: Apple.CloudKit.Retry<Timer>) -> Self {
        let account = self
        return Self(
            status: { _ throws(Apple.CloudKit.Failure) in
                try await retry { () throws(Apple.CloudKit.Failure) in try await account.status() }
            },
            user: { _ throws(Apple.CloudKit.Failure) in
                try await retry { () throws(Apple.CloudKit.Failure) in try await account.user() }
            }
        )
    }
}

extension Apple.CloudKit.Database {
    func retrying<Timer>(_ retry: Apple.CloudKit.Retry<Timer>) -> Self {
        Self(records: records.retrying(retry), zones: zones.retrying(retry))
    }
}

extension Apple.CloudKit.Records {
    func retrying<Timer>(_ retry: Apple.CloudKit.Retry<Timer>) -> Self {
        let records = self
        return Self(
            find: { input throws(Apple.CloudKit.Failure) in
                try await retry { () throws(Apple.CloudKit.Failure) in try await records.find(input.id) }
            },
            list: { input throws(Apple.CloudKit.Failure) in
                try await retry { () throws(Apple.CloudKit.Failure) in try await records.list(input.ids, keys: input.keys) }
            },
            modify: { input throws(Apple.CloudKit.Failure) in
                try await retry { () throws(Apple.CloudKit.Failure) in
                    try await records.modify(
                        saving: input.records,
                        deleting: input.ids,
                        policy: input.policy,
                        atomically: input.isAtomic
                    )
                }
            }
        )
    }
}

extension Apple.CloudKit.Zones {
    func retrying<Timer>(_ retry: Apple.CloudKit.Retry<Timer>) -> Self {
        let zones = self
        return Self(
            modify: { input throws(Apple.CloudKit.Failure) in
                try await retry { () throws(Apple.CloudKit.Failure) in
                    try await zones.modify(saving: input.zones, deleting: input.ids)
                }
            }
        )
    }
}

extension Apple.CloudKit.Shares {
    func retrying<Timer>(_ retry: Apple.CloudKit.Retry<Timer>) -> Self {
        let shares = self
        return Self(
            metadata: { input throws(Apple.CloudKit.Failure) in
                try await retry { () throws(Apple.CloudKit.Failure) in
                    try await shares.metadata(input.link, withRoot: input.isRootWanted)
                }
            },
            accept: { input throws(Apple.CloudKit.Failure) in
                try await retry { () throws(Apple.CloudKit.Failure) in try await shares.accept(input.metadata) }
            }
        )
    }
}
