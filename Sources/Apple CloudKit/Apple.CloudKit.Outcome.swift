#if canImport(CloudKit)
    extension Apple.CloudKit {
        public struct Outcome<ID: Hashable & Sendable, Value: Sendable>: Sendable {
            public let saved: [ID: Result<Value, Apple.CloudKit.Failure>]

            public let deleted: [ID: Result<Void, Apple.CloudKit.Failure>]

            public init(
                saved: [ID: Result<Value, Apple.CloudKit.Failure>],
                deleted: [ID: Result<Void, Apple.CloudKit.Failure>]
            ) {
                self.saved = saved
                self.deleted = deleted
            }
        }
    }

    extension Apple.CloudKit.Outcome {
        public func saved(_ id: ID) throws(Apple.CloudKit.Failure) -> Value {
            guard let result = saved[id] else { throw .unanswered }
            return try result.get()
        }

        public func deleted(_ id: ID) throws(Apple.CloudKit.Failure) {
            guard let result = deleted[id] else { throw .unanswered }
            try result.get()
        }
    }
#endif
