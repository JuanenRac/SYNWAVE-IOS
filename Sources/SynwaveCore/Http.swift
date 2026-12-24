// =============================================================================
// SYNWAVE - Http.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// Requests over HTTPS only, with the certificate of the equipment when one is given. No redirect is followed, so a
// secret never goes anywhere but to the address it was meant for.

import CryptoKit
import Foundation
import Security

/// Where a request goes: `https://host:port`, the certificate expected there and the way to it.
public struct Target: Hashable, Sendable {
    public let base: String
    public let pin: String?
    public let path: ServerPath

    public init(base: String, pin: String? = nil, path: ServerPath = .ethernet) {
        self.base = base
        self.pin = pin
        self.path = path
    }
}

/// Why there is no answer.
public enum Lost: Equatable, Sendable { case unreachable, certificate, noNetwork, tooLarge }

public enum Reply: Equatable, Sendable {
    case got(status: Int, body: String)
    case none(Lost)
}

/// The body of a request: a short JSON text, or a file that is sent as it is read.
public enum Payload: Equatable, Sendable {
    case json(String)
    case file(URL)

    public var type: String {
        switch self {
        case .json: return "application/json"
        case .file: return "application/octet-stream"
        }
    }
}

public struct HttpRequest: Equatable, Sendable {
    public var target: Target
    public var method: String
    public var route: String
    public var bearer: String?
    public var payload: Payload?
    public var headers: [String: String]
    public var limit: Int
    public var timeout: TimeInterval

    public init(
        target: Target, method: String, route: String, bearer: String? = nil, payload: Payload? = nil,
        headers: [String: String] = [:], limit: Int = 65_536, timeout: TimeInterval = 15
    ) {
        self.target = target
        self.method = method
        self.route = route
        self.bearer = bearer
        self.payload = payload
        self.headers = headers
        self.limit = limit
        self.timeout = timeout
    }
}

public protocol Transport: Sendable {
    func perform(_ request: HttpRequest, url: URL) async -> Reply
}

public func fingerprint(of certificate: Data) -> String {
    SHA256.hash(data: certificate).map { String(format: "%02x", $0) }.joined()
}

/// One request. Anything that is not https is refused before it reaches the network.
public struct Http: Sendable {
    private let transport: Transport

    public init(_ transport: Transport = URLSessionTransport()) { self.transport = transport }

    public func send(_ request: HttpRequest) async -> Reply {
        guard let url = URL(string: request.target.base + request.route), url.scheme?.lowercased() == "https" else {
            return .none(.certificate)
        }
        // A value that cannot travel in a header.
        let values = [request.bearer ?? ""] + request.headers.values
        if values.contains(where: { $0.contains(where: { $0 == "\r" || $0 == "\n" || $0 == "\r\n" }) }) { return .none(.unreachable) }
        return await transport.perform(request, url: url)
    }
}

/// Accepts exactly the certificate of the equipment when one is given, whatever signed it, and no other; without one,
/// the authorities of the system decide.
private class Guard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let pin: String?
    private let lock = NSLock()
    private var refused = false

    init(pin: String?) { self.pin = pin }

    var refusedCertificate: Bool {
        lock.lock()
        defer { lock.unlock() }
        return refused
    }

    func urlSession(
        _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard let pin, challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate]
        if let leaf = chain?.first, fingerprint(of: SecCertificateCopyData(leaf) as Data) == pin {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            lock.lock()
            refused = true
            lock.unlock()
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

private let certificateErrors: Set<URLError.Code> = [
    .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid,
    .secureConnectionFailed, .clientCertificateRejected, .clientCertificateRequired,
]

public struct URLSessionTransport: Transport {
    public init() {}

    public func perform(_ request: HttpRequest, url: URL) async -> Reply {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.waitsForConnectivity = false
        // The Wi-Fi of the wall screen is never reached over the mobile network.
        configuration.allowsCellularAccess = request.target.path != .screenWifi
        let check = Guard(pin: request.target.pin)
        let session = URLSession(configuration: configuration, delegate: check, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var wire = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: request.timeout)
        wire.httpMethod = request.method
        if let bearer = request.bearer { wire.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        for (name, value) in request.headers { wire.setValue(value, forHTTPHeaderField: name) }
        if let payload = request.payload { wire.setValue(payload.type, forHTTPHeaderField: "Content-Type") }
        do {
            let data: Data
            let response: URLResponse
            switch request.payload {
            case .file(let file)?:
                (data, response) = try await session.upload(for: wire, fromFile: file)
            case .json(let text)?:
                (data, response) = try await session.upload(for: wire, from: Data(text.utf8))
            case nil:
                (data, response) = try await session.data(for: wire)
            }
            guard let status = (response as? HTTPURLResponse)?.statusCode else { return .none(.unreachable) }
            // Half a file is not a file.
            if data.count > request.limit { return .none(.tooLarge) }
            return .got(status: status, body: String(decoding: data, as: UTF8.self))
        } catch let error as URLError {
            if check.refusedCertificate || certificateErrors.contains(error.code) { return .none(.certificate) }
            if error.code == .notConnectedToInternet || error.code == .dataNotAllowed { return .none(.noNetwork) }
            return .none(.unreachable)
        } catch {
            return .none(check.refusedCertificate ? .certificate : .unreachable)
        }
    }
}

/// Receives a body with no end of its own, piece by piece, with the same certificate check and no redirect.
private final class StreamGuard: Guard, URLSessionDataDelegate, @unchecked Sendable {
    private let data: @Sendable (Data) -> Void
    private let ended: @Sendable (Bool) -> Void
    private var accepted = false

    init(pin: String?, data: @escaping @Sendable (Data) -> Void, ended: @escaping @Sendable (Bool) -> Void) {
        self.data = data
        self.ended = ended
        super.init(pin: pin)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        accepted = (response as? HTTPURLResponse)?.statusCode == 200
        completionHandler(accepted ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive piece: Data) { data(piece) }

    /// True when it could not be read: refused, or cut with an error.
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        ended(!accepted || error != nil)
    }
}

/// A GET that is read as it arrives, over https only. `cancel` ends it, and nothing is told after that.
public final class ByteStream: @unchecked Sendable {
    private let session: URLSession

    public init?(
        target: Target, route: String, bearer: String, data: @escaping @Sendable (Data) -> Void,
        ended: @escaping @Sendable (Bool) -> Void
    ) {
        guard let url = URL(string: target.base + route), url.scheme?.lowercased() == "https",
              !bearer.contains(where: { $0.isNewline }) else { return nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.waitsForConnectivity = false
        configuration.allowsCellularAccess = target.path != .screenWifi
        // Time without a byte; the stream itself has no end.
        configuration.timeoutIntervalForRequest = 15
        session = URLSession(configuration: configuration, delegate: StreamGuard(pin: target.pin, data: data, ended: ended), delegateQueue: nil)
        var wire = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        wire.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        session.dataTask(with: wire).resume()
    }

    public func cancel() { session.invalidateAndCancel() }
}
