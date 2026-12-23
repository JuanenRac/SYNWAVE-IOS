// =============================================================================
// SYNWAVE - ServerSettings.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// Where the server is. Only HTTPS: unlike the Android application, plain http is not accepted for any address.

import Foundation

/// The two ways from the phone to the server.
public enum ServerPath: String, Sendable, CaseIterable { case ethernet = "ETHERNET", screenWifi = "SCREEN_WIFI" }

/// Which way to use; auto tries the equipment network first and then the Wi-Fi of the wall screen.
public enum PathChoice: String, Sendable, CaseIterable { case auto = "AUTO", ethernet = "ETHERNET", screenWifi = "SCREEN_WIFI" }

public let httpsPort = 443

public struct Address: Equatable, Sendable {
    public let host: String
    public let port: Int

    public init(host: String, port: Int) {
        self.host = host
        self.port = port
    }

    public func url(_ route: String) -> String { "https://\(host):\(port)\(route)" }
}

/// An address as typed: `host`, `host:port` or `https://host:port`; IPv6 goes in brackets. A path, a user, a query or a
/// scheme other than https is refused. Nil when the text is not such an address.
public func parseAddress(_ text: String) -> Address? {
    var rest = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
    if rest.isEmpty || rest.contains(where: { $0.isWhitespace }) { return nil }
    if let mark = rest.range(of: "://") {
        guard rest[..<mark.lowerBound].lowercased() == "https" else { return nil }
        rest = rest[mark.upperBound...]
    }
    if rest.hasSuffix("/") { rest = rest.dropLast() }
    if rest.contains(where: { "/?#@\\".contains($0) }) { return nil }
    let host: Substring
    var port: Substring?
    if rest.hasPrefix("[") {
        guard let close = rest.firstIndex(of: "]") else { return nil }
        let inner = rest[rest.index(after: rest.startIndex)..<close]
        guard inner.contains(":"), inner.allSatisfy({ $0.isHexDigit || $0 == ":" || $0 == "." }) else { return nil }
        host = rest[...close]
        let after = rest[rest.index(after: close)...]
        if !after.isEmpty {
            guard after.hasPrefix(":") else { return nil }
            port = after.dropFirst()
        }
    } else {
        let parts = rest.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count <= 2 else { return nil }
        host = parts[0]
        if parts.count == 2 { port = parts[1] }
        guard !host.isEmpty, !host.hasPrefix("-"), !host.hasPrefix("."),
              host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == ".") }) else { return nil }
    }
    guard let port else { return Address(host: String(host), port: httpsPort) }
    guard !port.isEmpty, port.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(port), (1...65535).contains(number) else { return nil }
    return Address(host: String(host), port: number)
}

/// The SHA-256 of a certificate as 64 lower-case hexadecimal digits; colons and spaces are accepted. Nil when it is not one.
public func parseFingerprint(_ text: String) -> String? {
    let digits = text.filter { !($0 == ":" || $0.isWhitespace) }.lowercased()
    return digits.count == 64 && digits.allSatisfy({ "0123456789abcdef".contains($0) }) ? digits : nil
}

/// Nothing is configured from the factory, so the application connects nowhere until it is told where.
public struct ServerSettings: Equatable, Sendable {
    public var ethernetAddress: String
    public var screenWifiAddress: String
    public var fingerprint: String
    public var choice: PathChoice

    public init(ethernetAddress: String = "", screenWifiAddress: String = "", fingerprint: String = "", choice: PathChoice = .auto) {
        self.ethernetAddress = ethernetAddress
        self.screenWifiAddress = screenWifiAddress
        self.fingerprint = fingerprint
        self.choice = choice
    }
}

public struct Endpoint: Equatable, Sendable {
    public let path: ServerPath
    public let address: Address
    public let fingerprint: String?

    public init(path: ServerPath, address: Address, fingerprint: String?) {
        self.path = path
        self.address = address
        self.fingerprint = fingerprint
    }

    /// The same place for the requests of an account: a session is only ever sent back to the one that gave it.
    public var target: Target { Target(base: address.url(""), pin: fingerprint, path: path) }
}

/// The places to try, in order. A fingerprint that cannot be read leaves none, so a mistake never weakens the check.
/// The Wi-Fi of the screen has no public certificate, so it is only used with a fingerprint.
public func endpoints(_ settings: ServerSettings) -> [Endpoint] {
    var pin: String?
    if !settings.fingerprint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        guard let read = parseFingerprint(settings.fingerprint) else { return [] }
        pin = read
    }
    var places: [Endpoint] = []
    if settings.choice != .screenWifi, let address = parseAddress(settings.ethernetAddress) {
        places.append(Endpoint(path: .ethernet, address: address, fingerprint: pin))
    }
    if settings.choice != .ethernet, pin != nil, let address = parseAddress(settings.screenWifiAddress) {
        places.append(Endpoint(path: .screenWifi, address: address, fingerprint: pin))
    }
    return places
}
