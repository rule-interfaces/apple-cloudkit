#if canImport(CloudKit)
    public import Apple_CloudKit

    extension Apple.CloudKit {
        public struct Memory: Sendable {
            public let container: String

            public let account: Account

            public let `public`: Database

            public let `private`: Database

            public let shared: Database

            public init(
                container: String = "iCloud.example",
                status: CKAccountStatus = .available,
                files: Files = .temporary
            ) {
                let account = Account(status: status)
                self.container = container
                self.account = account
                self.public = Database(scope: .public, account: account, files: files)
                self.private = Database(scope: .private, account: account, files: files)
                self.shared = Database(scope: .shared, account: account, files: files)
            }
        }
    }

    extension Apple.CloudKit.Memory {
        public var cloud: Apple.CloudKit {
            let memory = self
            return Apple.CloudKit(
                account: Apple.CloudKit.Account(
                    status: { _ in await memory.account.status },
                    user: { _ throws(Apple.CloudKit.Failure) in try await memory.account.user() }
                ),
                public: `public`.answers,
                private: `private`.answers,
                shared: shared.answers,
                shares: Apple.CloudKit.Shares(
                    metadata: { input throws(Apple.CloudKit.Failure) in
                        try await memory.metadata(input.link, withRoot: input.isRootWanted)
                    },
                    accept: { input throws(Apple.CloudKit.Failure) in
                        guard let root = input.metadata.record else { throw .refused(CKError(.invalidArguments)) }
                        return try await memory.shared.admit(input.metadata.share, root: root)
                    }
                )
            )
        }

        public static func url(of share: CKRecord.ID) -> URL {
            URL(filePath: "/share")
                .appending(path: share.zoneID.ownerName)
                .appending(path: share.zoneID.zoneName)
                .appending(path: share.recordName)
        }

        func metadata(
            _ link: Apple.CloudKit.Share.Link,
            withRoot isRootWanted: Bool
        ) async throws(Apple.CloudKit.Failure) -> Apple.CloudKit.Share.Metadata {
            for database in [`private`, shared] {
                guard let found = try await database.shared(link) else { continue }
                return Apple.CloudKit.Share.Metadata(
                    container: container,
                    share: found.share,
                    root: found.root?.recordID,
                    record: isRootWanted ? found.root : nil
                )
            }
            throw .refused(CKError(.unknownItem))
        }
    }
#endif
