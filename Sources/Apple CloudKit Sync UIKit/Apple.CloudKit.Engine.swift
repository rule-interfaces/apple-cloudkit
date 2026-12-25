#if Sync && canImport(CloudKit) && canImport(UIKit) && os(iOS)
    public import Apple_CloudKit_Sync
    public import UIKit

    extension Apple.CloudKit.Engine {
        @MainActor public func send(onResignActive center: NotificationCenter = .default) async {
            await send(on: UIApplication.willResignActiveNotification, of: center) {
                let identifier = UIApplication.shared.beginBackgroundTask()
                return { UIApplication.shared.endBackgroundTask(identifier) }
            }
        }
    }
#endif
