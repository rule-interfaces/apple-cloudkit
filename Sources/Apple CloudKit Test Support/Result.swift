#if canImport(CloudKit)
    extension Result where Success: ~Copyable {
        var isFailure: Bool {
            switch self {
            case .success: false
            case .failure: true
            }
        }
    }
#endif
