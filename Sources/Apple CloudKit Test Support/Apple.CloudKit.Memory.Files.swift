#if canImport(CloudKit)
    public import Apple_CloudKit

    extension Apple.CloudKit.Memory {
        @Interface
        public struct Files: Files.Interface, Sendable {
            public protocol Interface {
                func load(_ url: URL) throws(Apple.CloudKit.Failure) -> Data
                func keep(_ data: Data) throws(Apple.CloudKit.Failure) -> URL
            }
        }
    }

    extension Apple.CloudKit.Memory.Files {
        public static var temporary: Self {
            Self(
                load: { input throws(Apple.CloudKit.Failure) in
                    do {
                        return try Data(contentsOf: input.url)
                    } catch {
                        throw Apple.CloudKit.Failure(error)
                    }
                },
                keep: { input throws(Apple.CloudKit.Failure) in
                    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
                    do {
                        try input.data.write(to: url)
                    } catch {
                        throw Apple.CloudKit.Failure(error)
                    }
                    return url
                }
            )
        }
    }
#endif
