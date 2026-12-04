//
//  Keychain.swift
//  Theatre
//
//  The TMDB key lives in the Keychain, never in DropletPreferencesService:
//  preferences are plain UserDefaults in Droppy's own domain, readable by
//  anything that can read Droppy's preferences file.
//

import Foundation
import Security

enum Keychain {
    private static let service = "droplet.theatre"
    private static let account = "tmdb-credential"

    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    static func read() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        var result: AnyObject?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    @discardableResult
    static func save(_ value: String) -> Bool {
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = Data(value.utf8)
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func delete() {
        SecItemDelete(query as CFDictionary)
    }
}
