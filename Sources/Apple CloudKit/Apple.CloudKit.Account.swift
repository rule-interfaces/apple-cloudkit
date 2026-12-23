#if canImport(CloudKit)
    public import CloudKit
    public import Interface

    extension Apple.CloudKit {
        @Interface
        public struct Account: Account.Interface, Sendable {
            public protocol Interface {
                func status() async throws(Apple.CloudKit.Failure) -> CKAccountStatus
                func user() async throws(Apple.CloudKit.Failure) -> CKRecord.ID
            }
        }
    }

    extension Apple.CloudKit.Account {
        public static func container(_ container: CKContainer) -> Self {
            Self(
                status: { _ throws(Apple.CloudKit.Failure) in
                    try await Apple.CloudKit.Failure.lift { try await container.accountStatus() }
                },
                user: { _ throws(Apple.CloudKit.Failure) in
                    try await Apple.CloudKit.Failure.lift { try await container.userRecordID() }
                }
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
#endif
