import Foundation
import Security
import LocalAuthentication

enum KeychainService {
    private static let service = "com.local.WrtPulse"
    private static let profilesKey = "wrtpulse_router_profiles_v2"
    private static let activeIdKey = "wrtpulse_active_router_id_v2"

    static func savePassword(_ password: String, for routerId: UUID) {
        let account = "router-pw-\(routerId.uuidString)"
        let data = Data(password.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    static func loadPassword(for routerId: UUID) -> String {
        let account = "router-pw-\(routerId.uuidString)"
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func deletePassword(for routerId: UUID) {
        let account = "router-pw-\(routerId.uuidString)"
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func saveProfiles(_ profiles: [RouterProfile], activeId: UUID?) {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: profilesKey)
        }
        if let activeId {
            UserDefaults.standard.set(activeId.uuidString, forKey: activeIdKey)
        } else {
            UserDefaults.standard.removeObject(forKey: activeIdKey)
        }
    }

    static func loadProfiles() -> (profiles: [RouterProfile], activeId: UUID?) {
        guard let data = UserDefaults.standard.data(forKey: profilesKey),
              let profiles = try? JSONDecoder().decode([RouterProfile].self, from: data) else {
            return ([], nil)
        }
        let activeStr = UserDefaults.standard.string(forKey: activeIdKey)
        let activeId = activeStr.flatMap(UUID.init(uuidString:)) ?? profiles.first?.id
        return (profiles, activeId)
    }

    static func authenticateBiometrics() async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return true }
        return await withCheckedContinuation { cont in
            context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "Unlock WrtPulse to manage your OpenWrt router"
            ) { success, _ in
                cont.resume(returning: success)
            }
        }
    }
}
