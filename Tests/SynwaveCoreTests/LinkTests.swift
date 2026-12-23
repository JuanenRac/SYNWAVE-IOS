// =============================================================================
// SYNWAVE - LinkTests.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// Addresses, the state of the link, the health question and what is said of the request to mute.

import XCTest
@testable import SynwaveCore

/// Answers from a table, and remembers what was asked.
final class FakeTransport: Transport, @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [HttpRequest] = []
    private let answer: @Sendable (HttpRequest) -> Reply

    init(_ answer: @escaping @Sendable (HttpRequest) -> Reply) { self.answer = answer }

    var requests: [HttpRequest] {
        lock.lock()
        defer { lock.unlock() }
        return seen
    }

    func perform(_ request: HttpRequest, url: URL) async -> Reply {
        remember(request)
        return answer(request)
    }

    private func remember(_ request: HttpRequest) {
        lock.lock()
        defer { lock.unlock() }
        seen.append(request)
    }
}

let pin = String(repeating: "ab", count: 32)
private let healthy = #"{"service":"SYNWAVE-SERVER","status":"ok","version":"0.0.2"}"#

final class LinkTests: XCTestCase {
    private let place = Endpoint(path: .ethernet, address: Address(host: "192.168.1.2", port: 443), fingerprint: nil)

    func testOnlyHttpsAddressesAreAccepted() {
        XCTAssertEqual(parseAddress("radio.local"), Address(host: "radio.local", port: 443))
        XCTAssertEqual(parseAddress(" https://192.168.0.5:8470/ "), Address(host: "192.168.0.5", port: 8470))
        XCTAssertEqual(parseAddress("[fd00::2]:8443"), Address(host: "[fd00::2]", port: 8443))
        for wrong in ["http://192.168.0.5", "HTTP://10.0.0.1", "ftp://x", "", "a b", "host:", "host:0", "host:70000", "host/path",
                      "user@host", "host?x=1", "host#a", "[zz]", "a:1:2"] {
            XCTAssertNil(parseAddress(wrong), wrong)
        }
        XCTAssertEqual(parseAddress("host")?.url("/api/health"), "https://host:443/api/health")
    }

    func testNothingButHttpsReachesTheNetwork() async {
        let transport = FakeTransport { _ in .got(status: 200, body: "") }
        let reply = await Http(transport).send(HttpRequest(target: Target(base: "http://192.168.0.5:80"), method: "GET", route: "/api/health"))
        XCTAssertEqual(reply, .none(.certificate))
        let header = await Http(transport).send(
            HttpRequest(target: Target(base: "https://192.168.0.5:443"), method: "GET", route: "/x", bearer: "a\r\nb"))
        XCTAssertEqual(header, .none(.unreachable))
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testTheWifiOfTheScreenNeedsTheFingerprint() {
        var settings = ServerSettings(ethernetAddress: "192.168.0.5", screenWifiAddress: "192.168.4.1")
        XCTAssertEqual(endpoints(settings).map(\.path), [.ethernet])
        settings.fingerprint = pin.uppercased()
        XCTAssertEqual(endpoints(settings).map(\.path), [.ethernet, .screenWifi])
        XCTAssertEqual(endpoints(settings).first?.fingerprint, pin)
        settings.choice = .screenWifi
        XCTAssertEqual(endpoints(settings).map(\.path), [.screenWifi])
        settings.fingerprint = "1234"
        XCTAssertTrue(endpoints(settings).isEmpty)
    }

    func testTheStateOfTheLink() {
        var tracker = LinkTracker()
        XCTAssertEqual(tracker.view(configured: false, now: 0).connection, .notConfigured)
        XCTAssertEqual(tracker.view(configured: true, now: 0).connection, .connecting)
        let ticket = tracker.begin()
        tracker.succeeded(ticket, Answer(path: .ethernet, version: "1", mute: .confirmed), now: 100)
        XCTAssertEqual(tracker.view(configured: true, now: 105).connection, .connected)
        XCTAssertEqual(tracker.view(configured: true, now: 105).mute, .confirmed)
        let old = tracker.view(configured: true, now: 100 + staleAfter + 1)
        XCTAssertEqual(old.connection, .stale)
        XCTAssertEqual(old.mute, .unknown)
        tracker.failed(tracker.begin(), .certificate)
        XCTAssertEqual(tracker.view(configured: true, now: 106).connection, .notConnected)
        XCTAssertEqual(tracker.view(configured: true, now: 106).mute, .unknown)
        XCTAssertFalse(canSendCritical(.stale))
        tracker.reset()
        tracker.succeeded(ticket, Answer(path: .ethernet, version: "1"), now: 106)
        XCTAssertEqual(tracker.view(configured: true, now: 106).connection, .connecting)
    }

    func testAConfirmationIsNotRepeatedAgainstTheRfCondition() {
        func body(_ status: String, _ rf: String) -> String {
            #"{"status":"ok","data":{"rf_condition":"\#(rf)","mute_request":{"status":"\#(status)"}}}"#
        }
        XCTAssertEqual(muteOfTransmitter(body("CONFIRMED", "MUTED")), .confirmed)
        XCTAssertEqual(muteOfTransmitter(body("CONFIRMED", "ACTIVE")), .unconfirmed)
        XCTAssertEqual(muteOfTransmitter(body("REQUESTED", "ACTIVE")), .requested)
        XCTAssertEqual(muteOfTransmitter(body("OTHER", "MUTED")), .unknown)
        XCTAssertEqual(muteOfTransmitter(#"{"status":"ok","data":{}}"#), .noReport)
        XCTAssertEqual(muteOfTransmitter("nonsense"), .unknown)
    }

    func testTheHealthQuestionCarriesNoTokenAndSendsNoOrder() async {
        let transport = FakeTransport { request in
            request.route == "/api/health" ? .got(status: 200, body: healthy) : .got(status: 401, body: "")
        }
        let result = await probe(place, token: "secret-value", http: Http(transport))
        XCTAssertEqual(result, .ok(Answer(path: .ethernet, version: "0.0.2", mute: .refused)))
        XCTAssertEqual(transport.requests.map(\.method), ["GET", "GET"])
        XCTAssertEqual(transport.requests.map(\.bearer), [nil, "secret-value"])
    }

    func testAnotherServiceIsNotTakenForSynwave() async {
        let transport = FakeTransport { _ in .got(status: 200, body: #"{"service":"OTHER","status":"ok","version":"1"}"#) }
        let result = await probe(place, http: Http(transport))
        XCTAssertEqual(result, .failed(.notSynwave))
    }

    func testAWrongCertificateIsReportedBeforeAnythingElse() async {
        let second = Endpoint(path: .screenWifi, address: Address(host: "192.168.4.1", port: 443), fingerprint: pin)
        let result = await probeAll([place, second]) { $0.path == .ethernet ? .failed(.unreachable) : .failed(.certificate) }
        XCTAssertEqual(result, .failed(.certificate))
        let none = await probeAll([]) { _ in .failed(.unreachable) }
        XCTAssertNil(none)
    }
}
