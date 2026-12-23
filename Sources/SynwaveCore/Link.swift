// =============================================================================
// SYNWAVE - Link.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The state of the link with the server, the health question and what may be said of the request to mute.

import Foundation

public enum Connection: Equatable, Sendable { case notConfigured, connecting, connected, stale, notConnected }

/// Why the last attempt did not get an answer.
public enum Failure: Equatable, Sendable { case unreachable, certificate, notSynwave, noWifi }

/// A critical order is sent only over a live connection; it is never kept to be sent later.
public func canSendCritical(_ connection: Connection) -> Bool { connection == .connected }

/// An answer older than this is no longer the current state. In seconds.
public let staleAfter: TimeInterval = 10

/// What may be said of the request to mute. Only `confirmed` means that a reading said so. `noReport`: none was made, or
/// the server does not track it. `noToken` and `refused`: the server was not asked, or did not accept the token.
public enum Mute: Equatable, Sendable { case requested, confirmed, unconfirmed, noReport, noToken, refused, unknown }

/// Printable ASCII without spaces; anything else cannot travel in a header and no server gives it.
public func isToken(_ text: String) -> Bool {
    let scalars = text.unicodeScalars
    return (1...512).contains(scalars.count) && scalars.allSatisfy { (0x21...0x7E).contains($0.value) }
}

/// A confirmation of the mute is not repeated against the RF condition.
public func muteOf(_ transmitter: JSON) -> Mute {
    if !transmitter.has("mute_request") { return .noReport }
    switch transmitter["mute_request"]["status"].text {
    case "REQUESTED": return .requested
    case "CONFIRMED": return ["MUTED", "FAULT-MUTED"].contains(transmitter["rf_condition"].text) ? .confirmed : .unconfirmed
    case "UNCONFIRMED": return .unconfirmed
    default: return .unknown
    }
}

/// The state of the request to mute in the answer of `GET /api/v1/transmitter`.
public func muteOfTransmitter(_ body: String) -> Mute {
    guard let json = JSON.parse(body), json["status"].text == "ok", json["data"].object != nil else { return .unknown }
    return muteOf(json["data"])
}

/// What the server answered and over which path.
public struct Answer: Equatable, Sendable {
    public let path: ServerPath
    public let version: String
    public let mute: Mute

    public init(path: ServerPath, version: String, mute: Mute = .noToken) {
        self.path = path
        self.version = version
        self.mute = mute
    }
}

/// The result of one attempt: an answer, or the reason there is none.
public enum Attempt: Equatable, Sendable {
    case ok(Answer)
    case failed(Failure)
}

/// The version, when the body is the health answer of a SYNWAVE-SERVER that says it is well; nil otherwise.
public func versionOfHealth(_ body: String) -> String? {
    guard let json = JSON.parse(body), json["service"].text == "SYNWAVE-SERVER", json["status"].text == "ok" else { return nil }
    let version = json["version"].text
    return (1...32).contains(version.count) ? version : nil
}

private let probeTimeout: TimeInterval = 4

/// Asks the health route of one endpoint, and with a `token` also reads the transmitter. The health route gets no token,
/// and no order is ever sent.
public func probe(_ endpoint: Endpoint, token: String = "", http: Http) async -> Attempt {
    let health = await http.send(HttpRequest(target: endpoint.target, method: "GET", route: "/api/health", limit: 4_096, timeout: probeTimeout))
    switch health {
    case .none(.certificate): return .failed(.certificate)
    case .none(.tooLarge): return .failed(.notSynwave)
    case .none(.noNetwork): return .failed(endpoint.path == .screenWifi ? .noWifi : .unreachable)
    case .none(.unreachable): return .failed(.unreachable)
    case .got(let status, let body):
        guard status == 200, let version = versionOfHealth(body) else { return .failed(.notSynwave) }
        return .ok(Answer(path: endpoint.path, version: version, mute: await readMute(endpoint, token: token, http: http)))
    }
}

/// The request to mute, read with the same certificate check as the health route. A failure here is never good news.
private func readMute(_ endpoint: Endpoint, token: String, http: Http) async -> Mute {
    if token.isEmpty { return .noToken }
    if !isToken(token) { return .refused }
    let reply = await http.send(HttpRequest(
        target: endpoint.target, method: "GET", route: "/api/v1/transmitter", bearer: token, limit: 16_384, timeout: probeTimeout))
    switch reply {
    case .got(200, let body): return muteOfTransmitter(body)
    case .got(401, _), .got(403, _): return .refused
    default: return .unknown
    }
}

/// The state of the link, from the answers and failures of the attempts. Times are of a monotonic clock, in seconds.
/// A result of an attempt started before the last `reset` is dropped: it belongs to other settings.
public struct LinkTracker: Sendable {
    private var generation = 0
    private var answer: Answer?
    private var answeredAt: TimeInterval = 0
    private var failure: Failure?

    public init() {}

    public mutating func reset() {
        generation += 1
        answer = nil
        failure = nil
    }

    /// The ticket to give back with the result of an attempt.
    public func begin() -> Int { generation }

    public mutating func succeeded(_ ticket: Int, _ result: Answer, now: TimeInterval) {
        guard ticket == generation else { return }
        answer = result
        answeredAt = now
        failure = nil
    }

    public mutating func failed(_ ticket: Int, _ reason: Failure) {
        if ticket == generation { failure = reason }
    }

    public func view(configured: Bool, now: TimeInterval) -> LinkView {
        guard configured else { return LinkView(connection: .notConfigured) }
        let age = answer == nil ? nil : max(0, now - answeredAt)
        let connection: Connection
        if failure != nil {
            connection = .notConnected
        } else if let age {
            connection = age > staleAfter ? .stale : .connected
        } else {
            connection = .connecting
        }
        let mute = connection == .connected ? answer?.mute ?? .unknown : .unknown
        return LinkView(connection: connection, path: answer?.path, version: answer?.version, age: age, failure: failure, mute: mute)
    }
}

/// What the screen shows. `path`, `version` and `age` belong to the last answer and may be old: `connection` says so.
public struct LinkView: Equatable, Sendable {
    public var connection: Connection
    public var path: ServerPath?
    public var version: String?
    public var age: TimeInterval?
    public var failure: Failure?
    /// Unlike the fields above it is never an old value: anything but a live connection is unknown.
    public var mute: Mute = .unknown
}

/// Tries the endpoints in order and returns the first answer. With no answer, a certificate that is not the expected one
/// is reported before anything else. Nil when there is nothing to try.
public func probeAll(_ places: [Endpoint], attempt: (Endpoint) async -> Attempt) async -> Attempt? {
    var failures: [Failure] = []
    for place in places {
        switch await attempt(place) {
        case .ok(let answer): return .ok(answer)
        case .failed(let reason): failures.append(reason)
        }
    }
    guard let first = failures.first else { return nil }
    return .failed(failures.contains(.certificate) ? .certificate : first)
}
