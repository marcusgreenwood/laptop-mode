import CryptoKit
import LocalAuthentication
import SwiftUI

enum MacUnlock {
    static func query(_ pair: HostPair) -> [String: Any] {
        let id = Data(SHA256.hash(data: Data((pair.host + "|" + pair.token).utf8))).base64EncodedString()
        return [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "LaptopMode.Unlock",
            kSecAttrAccount as String: id,
        ]
    }
    static func remove(_ pair: HostPair) -> Bool {
        let result = SecItemDelete(query(pair) as CFDictionary)
        return result == errSecSuccess || result == errSecItemNotFound
    }
    static func save(_ value: String, for pair: HostPair) async -> Bool {
        let context = LAContext()
        guard !value.isEmpty, value.utf8.count <= 512, !value.contains(where: { $0.isNewline }),
            (try? await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics, localizedReason: "Protect this Mac password")) == true,
            let acl = SecAccessControlCreateWithFlags(
                nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil)
        else { return false }
        var item = query(pair)
        item[kSecAttrAccessControl as String] = acl
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecUseAuthenticationContext as String] = context
        return remove(pair) && SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
    @MainActor static func unlock(_ remote: Remote) async -> String {
        guard let pair = remote.pair, let ticket = remote.ticket,
            await remote.requestTool(.init(action: "loginReady")) != nil
        else { return "The Mac has no verified login password field." }
        let context = LAContext()
        guard
            (try? await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics, localizedReason: "Unlock " + pair.host)) == true
        else { return "Authentication cancelled." }
        var item = query(pair)
        item[kSecReturnData as String] = true
        item[kSecUseAuthenticationContext as String] = context
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess, let data = result as? Data,
            remote.ticket == ticket
        else { return "Check your saved Mac password and pairing." }
        return await remote.requestTool(.init(action: "loginSubmit", data: data))?.detail
            ?? "The login field is unavailable. Unlock on your Mac."
    }
}

struct UnlockSetup: View {
    @ObservedObject var remote: Remote
    @State private var password = ""
    @State private var message = ""
    var body: some View {
        if let pair = remote.pair {
            Section {
                SecureField("Mac password", text: $password)
                Button("Save with Face ID") {
                    let value = password
                    password = ""
                    Task {
                        message =
                            await MacUnlock.save(value, for: pair)
                            ? "Saved on this iPhone." : "Could not save the password."
                    }
                }.disabled(password.isEmpty)
                Button("Forget password", role: .destructive) {
                    password = ""
                    message = MacUnlock.remove(pair) ? "Removed." : "Removal failed."
                }
                if !message.isEmpty { Text(message) }
            } header: {
                Text("Mac unlock · " + pair.host)
            } footer: {
                Text(
                    "Optional. After biometric authentication your password goes to the paired host over TLS. Works only when macOS exposes the locked session’s password field to Accessibility. Cannot sign in after restart."
                )
            }
        }
    }
}
