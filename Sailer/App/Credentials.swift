import Foundation
import Security

/// The username and password, in the Keychain: encrypted by the system, only
/// readable by Sailer on this device, and left out of backups and iCloud.
enum Credentials {
    struct Pair: Codable { let username: String, password: String }

    private static let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword, kSecAttrService: "cl.erz.sailer", kSecAttrAccount: "u-cursos",
    ]

    static func save(_ username: String, _ password: String) {
        guard let data = try? JSONEncoder().encode(Pair(username: username, password: password)) else { return }
        clear()
        var item = query
        item[kSecValueData] = data
        item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    static func read() -> Pair? {
        var search = query
        search[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Pair.self, from: data)
    }

    static func clear() { SecItemDelete(query as CFDictionary) }
}
