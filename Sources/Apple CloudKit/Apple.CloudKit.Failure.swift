#if canImport(CloudKit)
    public import CloudKit
    public import Interface

    extension Apple.CloudKit {
        // UNFROZEN: more ways to fail outside CloudKit's own error can be added.
        public enum Failure: Swift.Error, Sendable {
            case refused(CKError)
            case unanswered
            case interrupted
            case unimplemented(Interface::Interface.Unimplemented.Error)
            case system(any Swift.Error)
        }
    }

    extension Apple.CloudKit.Failure {
        public init(_ error: any Swift.Error) {
            switch error {
            case let failure as Self: self = failure
            case let refusal as CKError: self = .refused(refusal)
            case is CancellationError: self = .interrupted
            default: self = .system(error)
            }
        }

        public var code: CKError.Code? {
            guard case .refused(let refusal) = self else { return nil }
            return refusal.code
        }

        static func lift<Value, Thrown>(
            _ body: () async throws(Thrown) -> Value
        ) async throws(Self) -> Value {
            do throws(Thrown) {
                return try await body()
            } catch {
                throw Self(error)
            }
        }
    }

    extension Apple.CloudKit.Failure: Interface::Interface.Unimplemented.Carrier {}
#endif
