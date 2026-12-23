// =============================================================================
// SYNWAVE - KeychainStore.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The remembered sign-in in the Keychain: readable only while the phone is unlocked and never copied to another one.

import Foundation
import Security
import SynwaveCore

struct KeychainStore: SecretStore {
    private func query(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "es.electrohobby3d.synwave.sign-in",
            kSecAttrAccount as String: key,
        ]
    }

    func get(_ key: String) -> String? {
        var ask = query(key)
        ask[kSecReturnData as String] = true
        ask[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(ask as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func put(_ key: String, _ value: String) {
        remove(key)
        var item = query(key)
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    func remove(_ key: String) {
        SecItemDelete(query(key) as CFDictionary)
    }
}
