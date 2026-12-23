#if canImport(CloudKit)
    public import CloudKit

    extension Apple.CloudKit.Share {
        public struct Metadata: Hashable, Sendable {
            public let container: String

            public let share: CKShare

            public let root: CKRecord.ID?

            public let record: CKRecord?

            public let native: CKShare.Metadata?

            public init(container: String, share: CKShare, root: CKRecord.ID?, record: CKRecord?) {
                self.container = container
                self.share = share
                self.root = root
                self.record = record
                self.native = nil
            }

            public init(_ native: CKShare.Metadata) {
                self.container = native.containerIdentifier
                self.share = native.share
                self.root = native.hierarchicalRootRecordID
                self.record = native.rootRecord
                self.native = native
            }
        }
    }
#endif
