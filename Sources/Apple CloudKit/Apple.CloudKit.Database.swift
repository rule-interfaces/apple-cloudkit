#if canImport(CloudKit)
    public import CloudKit
    public import Interface

    extension Apple.CloudKit {
        @Interface
        public struct Database: Database.Interface, Sendable {
            public protocol Interface {
                var records: Apple.CloudKit.Records { get }
                var zones: Apple.CloudKit.Zones { get }
            }
        }
    }

    extension Apple.CloudKit.Database {
        public static func database(_ database: CKDatabase) -> Self {
            Self(records: .database(database), zones: .database(database))
        }
    }

    extension Apple.CloudKit.Database {
        func retrying<Timer>(_ retry: Apple.CloudKit.Retry<Timer>) -> Self {
            Self(records: records.retrying(retry), zones: zones.retrying(retry))
        }
    }
#endif
