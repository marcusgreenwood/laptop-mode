import SwiftUI
import UserNotifications

@MainActor final class MacAlerts: ObservableObject {
    static let shared = MacAlerts()
    @Published var token: String?
    @Published var failure: String?
    func register() async {
        do {
            failure = nil
            guard try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]) else {
                failure = "Allow notifications for Laptop Mode in iOS Settings."
                return
            }
            UIApplication.shared.registerForRemoteNotifications()
        } catch { failure = "Notification permission unavailable." }
    }
}

extension LaptopAppDelegate {
    func application(_ application:UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken:Data) {
        MacAlerts.shared.token = deviceToken.map { String(format:"%02x",$0) }.joined()
    }
    func application(_ application:UIApplication,didFailToRegisterForRemoteNotificationsWithError error:Error) {
        MacAlerts.shared.failure = "Couldn’t register this iPhone with Apple Push Notifications."
    }
}

struct MacAlertSettings:View {
    @ObservedObject var remote:Remote
    @ObservedObject private var push = MacAlerts.shared
    var body:some View {
        Section {
            Toggle("Mirror Mac banners",isOn:Binding(get:{remote.alerts},set:{ enabled in
                remote.alerts = enabled
                if !enabled { remote.backgroundAlerts = false; remote.banner = nil }
                remote.native?.syncAlerts()
            }))
            if remote.alerts {
                Text(remote.alertState).foregroundStyle(.secondary)
                #if LAPTOP_PUSH
                Toggle("Background alerts",isOn:Binding(get:{remote.backgroundAlerts},set:{ enabled in
                    remote.backgroundAlerts = enabled
                    remote.native?.syncAlerts()
                }))
                if remote.backgroundAlerts, let failure = push.failure { Text(failure) }
                #else
                LabeledContent("Background alerts",value:"Needs push signing")
                #endif
            }
        } header: { Text("Mac notifications") } footer: {
            Text("Enable Forward new Mac banners in the Laptop Lab Host menu. Visible banners may include private text. Background alerts use Apple Push Notifications and hide the contents.")
        }
    }
}
