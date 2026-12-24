#if Sync && canImport(CloudKit)
    public import Apple_CloudKit
    public import Sync

    extension Apple.CloudKit.Share {
        public struct Invitation: Hashable, Identifiable, Sendable {
            public let container: String

            public let share: CKShare

            public init(container: String, share: CKShare) {
                self.container = container
                self.share = share
            }
        }
    }

    extension Apple.CloudKit.Share.Invitation {
        public var id: CKRecord.ID { share.recordID }

        public var invitation: Sync.Invitation? { share.url.map { Sync.Invitation(bytes: [Byte](utf8: $0.absoluteString)) } }
    }

    extension Sync.Invitation {
        var url: URL? { URL(string: String(decoding: bytes.map(\.bitPattern), as: UTF8.self)) }
    }
#endif
