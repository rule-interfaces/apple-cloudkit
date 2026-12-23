#if canImport(CloudKit)
    public import CloudKit

    extension Apple.CloudKit.Share {
        @frozen public enum Link: Hashable, Sendable {
            case url(URL)
            case share(CKShare)
        }
    }

    extension Apple.CloudKit.Share.Link {
        public var url: URL? {
            switch self {
            case .url(let url): url
            case .share(let share): share.url
            }
        }
    }
#endif
