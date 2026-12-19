import Foundation
import Security

enum TokenStore {
    struct Account: Codable, Equatable {
        var account: String
        var sdkToken: String
        var remark: String = ""
        var social: String? = nil
        var group: String? = nil
    }

    private static let service = "com.xiaotian.heal.login"
    private static let profileKey = "profile"
    private static let accountsKey = "accounts"
    private static let activeKey = "active"

    private static func readData(_ key: String) -> Data? {
        var item: CFTypeRef?
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        let st = SecItemCopyMatching(q as CFDictionary, &item)
        if st == errSecSuccess { return item as? Data }
        return nil
    }

    private static func writeData(_ key: String, _ data: Data?) {
        SecItemDelete([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ] as CFDictionary)
        if let d = data {
            SecItemAdd([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: key,
                kSecValueData as String: d
            ] as CFDictionary, nil)
        }
    }

    // 保存 loginauth 模板（其余字段沿用本次模板）
    static func save(_ dict: [String: Any]) {
        if let d = try? JSONSerialization.data(withJSONObject: dict) { writeData(profileKey, d) }
    }

    // 扩展/游戏改写时读取：模板 + 当前选中账号的 account/sdkToken
    static func load() -> [String: Any]? {
        var profile: [String: Any] = [:]
        if let d = readData(profileKey), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            profile = o
        }
        if let active = activeAccountId(), let a = accounts().first(where: { $0.account == active }) {
            profile["account"] = a.account
            profile["sdkToken"] = a.sdkToken
            return profile
        }
        return profile.isEmpty ? nil : profile
    }

    static func accounts() -> [Account] {
        guard let d = readData(accountsKey), let list = try? JSONDecoder().decode([Account].self, from: d) else { return [] }
        return list
    }

    static func saveAccounts(_ list: [Account]) {
        if let d = try? JSONEncoder().encode(list) { writeData(accountsKey, d) }
    }

    static func activeAccountId() -> String? {
        guard let d = readData(activeKey), let s = String(data: d, encoding: .utf8) else { return nil }
        return s
    }

    static func setActive(_ id: String) {
        writeData(activeKey, id.data(using: .utf8))
    }
}
