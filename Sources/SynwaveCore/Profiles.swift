// =============================================================================
// SYNWAVE - Profiles.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The servers saved on this phone and the optional remembered sign-in.

import Foundation

/// A named server. `values` are its connection settings; no secret is among them.
public struct Profile: Equatable, Sendable, Codable {
    public var name: String
    public var values: [String: String]

    public init(_ name: String, values: [String: String] = [:]) {
        self.name = name
        self.values = values
    }
}

public let profilesMax = 8
public let profileNameMax = 40

/// The servers saved on this phone and the one in use. There is always at least one.
public struct ProfileBook: Equatable, Sendable, Codable {
    public private(set) var profiles: [Profile]
    public private(set) var active: Int

    public init(profiles: [Profile] = [Profile("")], active: Int = 0) {
        self.profiles = profiles.isEmpty ? [Profile("")] : profiles
        self.active = min(max(active, 0), self.profiles.count - 1)
    }

    public var current: Profile { profiles[active] }

    public func select(_ index: Int) -> ProfileBook { profiles.indices.contains(index) ? ProfileBook(profiles: profiles, active: index) : self }

    public func update(_ profile: Profile) -> ProfileBook {
        var changed = profiles
        changed[active] = Profile(String(profile.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(profileNameMax)), values: profile.values)
        return ProfileBook(profiles: changed, active: active)
    }

    /// A new empty one, in use at once.
    public func add() -> ProfileBook {
        profiles.count >= profilesMax ? self : ProfileBook(profiles: profiles + [Profile("")], active: profiles.count)
    }

    /// Removes the one in use; the last one is only emptied.
    public func remove() -> ProfileBook {
        var left = profiles
        left.remove(at: active)
        return left.isEmpty ? ProfileBook() : ProfileBook(profiles: left, active: max(active - 1, 0))
    }

    public func encode() -> String {
        guard let data = try? JSONEncoder().encode(self) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Nil when the text is not a saved book.
    public static func decode(_ text: String) -> ProfileBook? {
        guard let read = try? JSONDecoder().decode(ProfileBook.self, from: Data(text.utf8)), !read.profiles.isEmpty else { return nil }
        return ProfileBook(profiles: Array(read.profiles.prefix(profilesMax)), active: read.active)
    }
}

public func settingsOf(_ profile: Profile) -> ServerSettings {
    ServerSettings(
        ethernetAddress: profile.values["ethernet"] ?? "",
        screenWifiAddress: profile.values["screen_wifi"] ?? "",
        fingerprint: profile.values["fingerprint"] ?? "",
        choice: PathChoice(rawValue: profile.values["path"] ?? "") ?? .auto)
}

public func profileOf(_ name: String, _ settings: ServerSettings) -> Profile {
    Profile(name, values: [
        "ethernet": settings.ethernetAddress, "screen_wifi": settings.screenWifiAddress,
        "fingerprint": settings.fingerprint, "path": settings.choice.rawValue,
    ])
}

/// Where the secrets are kept: the Keychain of the phone, a dictionary in the tests.
public protocol SecretStore {
    func get(_ key: String) -> String?
    func put(_ key: String, _ value: String)
    func remove(_ key: String)
}

public struct StoredCredentials: Equatable, Sendable {
    public let origin: String
    public let username: String
    public let password: String
}

/// "Remember me": off by default. The user and the password are kept in the secret store, for one server each.
public struct CredentialVault {
    private let store: SecretStore

    public init(_ store: SecretStore) { self.store = store }

    /// A blank user or password keeps nothing.
    public func save(_ origin: String, _ username: String, _ password: String) {
        let blank: (String) -> Bool = { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if blank(origin) || blank(username) || blank(password) { return }
        // The fields are joined by line breaks: a value with one cannot be kept faithfully.
        let broken: (Unicode.Scalar) -> Bool = { $0 == "\n" || $0 == "\r" }
        if origin.unicodeScalars.contains(where: broken) || username.unicodeScalars.contains(where: broken) { return }
        store.put(key(origin), "\(origin)\n\(username)\n\(password)")
    }

    /// The sign-in kept for `origin`; what cannot be read is dropped.
    public func load(_ origin: String) -> StoredCredentials? {
        guard let kept = store.get(key(origin)) else { return nil }
        let parts = kept.split(separator: "\n", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, parts[0] == origin else {
            store.remove(key(origin))
            return nil
        }
        return StoredCredentials(origin: parts[0], username: parts[1], password: parts[2])
    }

    public func forget(_ origin: String) { store.remove(key(origin)) }

    private func key(_ origin: String) -> String { "credentials|\(origin)" }
}
