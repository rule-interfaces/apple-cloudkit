#if canImport(CloudKit)
    public import Apple_CloudKit

    extension Apple.CloudKit.Memory {
        public actor Account {
            public private(set) var status: CKAccountStatus

            init(status: CKAccountStatus) {
                self.status = status
            }
        }
    }

    extension Apple.CloudKit.Memory.Account {
        public func become(_ status: CKAccountStatus) {
            self.status = status
        }

        func user() throws(Apple.CloudKit.Failure) -> CKRecord.ID {
            try check()
            return CKRecord.ID(recordName: "_user")
        }

        func check() throws(Apple.CloudKit.Failure) {
            switch status {
            case .available: return
            case .temporarilyUnavailable: throw .refused(CKError(.accountTemporarilyUnavailable))
            case .couldNotDetermine, .restricted, .noAccount: throw .refused(CKError(.notAuthenticated))
            @unknown default: throw .refused(CKError(.notAuthenticated))
            }
        }
    }
#endif
