#if Sync && canImport(CloudKit)
    import Apple_CloudKit
    import Sync

    extension Apple.CloudKit.Engine {
        struct Position: Codable, Hashable, Sendable {
            var `private`: Data?
            var shared: Data?
        }
    }

    extension Apple.CloudKit.Engine.Position {
        init(_ position: Sync.Position?) throws(Apple.CloudKit.Failure) {
            guard let position else {
                self.init()
                return
            }
            do {
                self = try JSONDecoder().decode(Self.self, from: Data(position.bytes.map(\.bitPattern)))
            } catch {
                throw Apple.CloudKit.Failure(error)
            }
        }

        subscript(_ scope: CKDatabase.Scope) -> Data? {
            get { scope == .shared ? shared : `private` }
            set { if scope == .shared { shared = newValue } else { `private` = newValue } }
        }

        func position() throws(Apple.CloudKit.Failure) -> Sync.Position {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            do {
                return Sync.Position(bytes: [Byte](bitPatterns: try encoder.encode(self)))
            } catch {
                throw Apple.CloudKit.Failure(error)
            }
        }

        static func data(of serialization: CKSyncEngine.State.Serialization) throws(Apple.CloudKit.Failure) -> Data {
            do {
                return try JSONEncoder().encode(serialization)
            } catch {
                throw Apple.CloudKit.Failure(error)
            }
        }

        static func serialization(_ json: Data) throws(Apple.CloudKit.Failure) -> CKSyncEngine.State.Serialization {
            let isArray = json.prefix(16).contains(UInt8(ascii: "["))
            var failure: Apple.CloudKit.Failure?
            for strategy: JSONDecoder.DataDecodingStrategy in isArray ? [.deferredToData, .base64] : [.base64, .deferredToData] {
                let decoder = JSONDecoder()
                decoder.dataDecodingStrategy = strategy
                do throws(any Swift.Error) {
                    return try decoder.decode(CKSyncEngine.State.Serialization.self, from: json)
                } catch {
                    failure = Apple.CloudKit.Failure(error)
                }
            }
            throw failure ?? .unanswered
        }
    }
#endif
