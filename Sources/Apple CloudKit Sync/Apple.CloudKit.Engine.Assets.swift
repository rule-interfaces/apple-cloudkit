#if Sync && canImport(CloudKit)
    import Apple_CloudKit
    import NIST_FIPS_180
    import Sync

    extension Apple.CloudKit.Engine {
        package struct Assets: Sendable {
            let folder: URL

            package init(folder: URL = URL.temporaryDirectory) {
                self.folder = folder
            }
        }
    }

    extension Apple.CloudKit.Engine.Assets {
        func read(_ asset: CKAsset) -> [Byte]? {
            guard let url = asset.fileURL else { return nil }
            do {
                return [Byte](bitPatterns: try Data(contentsOf: url))
            } catch {
                return nil
            }
        }

        func write(_ asset: Sync.Asset, _ bytes: [Byte]) throws(Apple.CloudKit.Failure) -> CKAsset {
            let name = asset.digest.bytes.map(\.bitPattern).map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()
            let url = folder.appending(component: name)
            do {
                try Data(bytes.map(\.bitPattern)).write(to: url)
            } catch {
                throw Apple.CloudKit.Failure(error)
            }
            return CKAsset(fileURL: url)
        }
    }
#endif
