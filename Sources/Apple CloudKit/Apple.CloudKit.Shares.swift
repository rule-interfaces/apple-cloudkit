#if canImport(CloudKit)
    public import CloudKit
    public import Interface

    extension Apple.CloudKit {
        @Interface
        public struct Shares: Shares.Interface, Sendable {
            public protocol Interface {
                func metadata(
                    _ link: Apple.CloudKit.Share.Link,
                    withRoot isRootWanted: Bool
                ) async throws(Apple.CloudKit.Failure) -> Apple.CloudKit.Share.Metadata

                func accept(_ metadata: Apple.CloudKit.Share.Metadata) async throws(Apple.CloudKit.Failure) -> CKShare
            }
        }
    }

    extension Apple.CloudKit.Shares {
        public static func container(_ container: CKContainer) -> Self {
            Self(
                metadata: { input throws(Apple.CloudKit.Failure) in
                    guard let url = input.link.url else { throw .refused(CKError(.invalidArguments)) }
                    let answers = container.metadata(url, withRoot: input.isRootWanted)
                    let metadata = try await Apple.CloudKit.Failure.lift { try await answers.first { _ in true } }
                    guard let metadata else { throw .unanswered }
                    return Apple.CloudKit.Share.Metadata(metadata)
                },
                accept: { input throws(Apple.CloudKit.Failure) in
                    guard let metadata = input.metadata.native else { throw .refused(CKError(.invalidArguments)) }
                    return try await Apple.CloudKit.Failure.lift { try await container.accept(metadata) }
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
#endif
