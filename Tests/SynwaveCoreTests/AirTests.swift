// =============================================================================
// SYNWAVE - AirTests.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// Arm, go on air and stop: nothing by itself, nothing twice, and stop whatever else is going on. All simulated.

import XCTest
@testable import SynwaveCore

private let armed = #","arm":{"arm_id":"a-1","summary_digest":"sha256:11","expires_at":"2030-01-01T00:00:45Z","#
    + #""summary":{"destination":"LOAD","warnings":["W"]}}"#

private func parsed(_ text: String) -> JSON { JSON.parse(text) ?? .null }

@MainActor
private final class AirApi: StationApi {
    var permissions = #"["read","inhibit","arm","transmit"]"#
    var state = "DISARMED_READY"
    var offered = true
    var lostAt: String?
    var answer: Answered<Envelope> = .ok(Envelope(parsed(#"{"resource":{}}"#), bootId: "boot"))
    /// When set, the next order to arm waits until it is let go.
    var holdArm = false
    var held: CheckedContinuation<Void, Never>?
    private(set) var sent: [Command] = []
    var actions: [String] { sent.map(\.action) }

    func read(_ target: Target, bearer: String, route: String) async -> Answered<Envelope> {
        let data: String
        switch route {
        case "/api/v1/me": data = #"{"actor":"maria","role":"operator","permissions":\#(permissions)}"#
        case "/api/v1/capabilities": data = #"{"arm":\#(offered)}"#
        case "/api/v1/system":
            let arm = state == "ARMED_MUTED" ? armed : ""
            let reference = lostAt.map { #","reference":{"source":"NONE","lost_at":"\#($0)"}"# } ?? ""
            data = #"{"config_generation":4,"simulated":true,"transmitter":{"state":"STOPPED","canonical_state":"\#(state)"\#(arm)\#(reference)}}"#
        default: data = "{}"
        }
        return .ok(Envelope(parsed(data), bootId: "boot"))
    }

    func send(_ target: Target, bearer: String, actor: String, command: Command) async -> Answered<Envelope> {
        sent.append(command)
        if holdArm && command.action == "transmitter.arm" {
            holdArm = false
            await withCheckedContinuation { held = $0 }
        }
        return answer
    }

    func restart(_ target: Target, bearer: String) async -> Answered<Envelope> { answer }
}

private final class FakeClock {
    var now: TimeInterval = 0
}

@MainActor
final class AirTests: XCTestCase {
    private let clock = FakeClock()

    private func controller(_ api: AirApi, signedIn: Bool = true) async -> StationController {
        let clock = clock
        let made = StationController(api: api, clock: { clock.now }, expired: {})
        made.use(Access(target: Target(base: "https://192.168.1.2:443"), bearer: "t", signedIn: signedIn))
        await made.refresh(.broadcast)
        return made
    }

    private func watching(_ api: AirApi, signedIn: Bool = true) async -> StationController {
        let clock = clock
        let made = StationController(api: api, clock: { clock.now }, expired: {})
        made.use(Access(target: Target(base: "https://192.168.1.2:443"), bearer: "t", signedIn: signedIn))
        await made.watchAir()
        return made
    }

    private let screens: [StationTopic?] = [nil, .station, .broadcast, .programme, .alarms, .settings, .system, .stations]

    func testTheStopButtonIsOnEveryScreenWhileArmedOrOnAir() async {
        for state in ["ARMED_MUTED", "TX_ACTIVE"] {
            let api = AirApi()
            api.state = state
            let station = await watching(api)
            XCTAssertTrue(screens.allSatisfy { station.stopShown(on: $0) }, state)
            api.state = "DISARMED_READY"
            await station.watchAir()
            XCTAssertEqual(screens.filter { station.stopShown(on: $0) }, [.broadcast])
            XCTAssertTrue(api.sent.isEmpty)
        }
    }

    func testAStopFromAnyScreenNeedsNothingElse() async {
        let api = AirApi()
        api.state = "TX_ACTIVE"
        let station = await watching(api)
        await station.stopEmission()
        XCTAssertEqual(api.actions, ["transmitter.stop"])
    }

    func testStoppingWithAQuestionOpenAnswersItWithNoAndOnlyStops() async {
        let api = AirApi()
        api.state = "TX_ACTIVE"
        let station = await watching(api)
        var refused = 0
        await station.stopInsteadOf { refused += 1 }
        XCTAssertEqual(refused, 1)
        XCTAssertEqual(api.actions, ["transmitter.stop"])
    }

    func testWithoutThePermissionNoOtherScreenShowsTheButton() async {
        let viewer = AirApi()
        viewer.permissions = #"["read"]"#
        viewer.state = "TX_ACTIVE"
        let looking = await watching(viewer)
        XCTAssertTrue(looking.air.live)
        XCTAssertFalse(looking.stopShown(on: nil))
        // On the pages of the station it stays, disabled, saying what is needed.
        XCTAssertTrue(looking.stopShown(on: .station))
        // A typed token only reads: nothing is asked for the button.
        let api = AirApi()
        api.state = "TX_ACTIVE"
        let typed = await watching(api, signedIn: false)
        XCTAssertFalse(typed.air.live)
        XCTAssertFalse(typed.stopShown(on: nil))
    }

    func testAnAuditorIsNotAskedForTheTransmitter() async {
        let api = AirApi()
        api.permissions = #"["audit"]"#
        api.state = "TX_ACTIVE"
        let station = await watching(api)
        await station.watchAir()
        XCTAssertFalse(station.air.live)
        XCTAssertFalse(station.stopShown(on: nil))
    }

    func testReadingSendsNothing() async {
        let api = AirApi()
        api.state = "ARMED_MUTED"
        let station = await controller(api)
        for _ in 0..<3 { await station.refresh(.broadcast) }
        XCTAssertTrue(api.sent.isEmpty)
        XCTAssertEqual(station.air.arming?.id, "a-1")
        XCTAssertTrue(station.air.live)
        XCTAssertEqual(station.station?.canonical, "ARMED_MUTED")
    }

    func testArmSaysWhatWasReadAndActivateWhatWasShown() async throws {
        let api = AirApi()
        let station = await controller(api)
        await station.requestArm(.load)
        let arm = try XCTUnwrap(api.sent.first)
        XCTAssertEqual(arm.route, "/api/v1/transmitter/arm-request")
        XCTAssertEqual(arm.parameters?["config_generation"].long, 4)
        XCTAssertEqual(arm.parameters?["boot_id"].text, "boot")
        XCTAssertEqual(arm.parameters?["destination"].text, "LOAD")
        api.state = "ARMED_MUTED"
        await station.refresh(.broadcast)
        let shown = try XCTUnwrap(station.air.arming)
        await station.requestActivate(Arming(id: shown.id, digest: "sha256:00", destination: "LOAD", warnings: [], expiresAt: ""))
        XCTAssertEqual(api.actions, ["transmitter.arm"])
        await station.requestActivate(shown)
        XCTAssertEqual(api.actions, ["transmitter.arm", "transmitter.activate"])
        XCTAssertEqual(api.sent.last?.parameters?["arm_id"].text, "a-1")
        XCTAssertEqual(api.sent.last?.parameters?["summary_digest"].text, "sha256:11")
    }

    func testAnOrderWithoutAnswerStaysUnconfirmedAndIsNotSentAgain() async {
        let api = AirApi()
        api.answer = .none(.unreachable)
        let station = await controller(api)
        await station.requestArm(.load)
        for _ in 0..<5 { await station.refresh(.broadcast) }
        XCTAssertEqual(station.lastOrder?.phase, .unconfirmed)
        XCTAssertTrue(station.stopShown)
        XCTAssertEqual(api.actions, ["transmitter.arm"])
    }

    func testARefusalIsShownWithItsReason() async {
        let api = AirApi()
        api.answer = .refused("LOCAL_ONLY")
        let station = await controller(api)
        await station.requestArm(.antenna)
        XCTAssertEqual(station.lastOrder, AirOrder(.arm, .refused, detail: "LOCAL_ONLY"))
    }

    func testAnOldReadingArmsNothingButStillStops() async throws {
        let api = AirApi()
        api.state = "ARMED_MUTED"
        let station = await controller(api)
        let shown = try XCTUnwrap(station.air.arming)
        clock.now = staleAfter + 1
        api.state = "DISARMED_READY"
        await station.requestActivate(shown)
        await station.requestArm(.load)
        XCTAssertTrue(api.sent.isEmpty)
        await station.stopEmission()
        XCTAssertEqual(api.sent.map(\.route), ["/api/v1/transmitter/stop"])
        XCTAssertNil(station.stopPhase)
    }

    func testTheTimeWithoutAReferenceIsRenewedOnlyWhileItIsLostAndByWhoMayArm() async throws {
        let kept = AirApi()
        let withReference = await controller(kept)
        await withReference.renewHoldover()
        XCTAssertTrue(kept.sent.isEmpty)
        let lost = AirApi()
        lost.lostAt = "2030-01-01T00:00:00Z"
        let station = await controller(lost)
        await station.renewHoldover()
        XCTAssertEqual(lost.sent.count, 1)
        let sent = try XCTUnwrap(lost.sent.first)
        XCTAssertEqual(sent.route, "/api/v1/clock/holdover/renew")
        XCTAssertEqual(sent.action, "holdover.renew")
        XCTAssertEqual(sent.target, "clock")
        XCTAssertEqual(sent.parameters?["confirm"].flag, true)
        let viewer = AirApi()
        viewer.permissions = #"["read"]"#
        viewer.lostAt = "2030-01-01T00:00:00Z"
        let looking = await controller(viewer)
        await looking.renewHoldover()
        XCTAssertTrue(viewer.sent.isEmpty)
    }

    func testSwitchedOffOrWithoutPermissionNothingIsArmed() async {
        let off = AirApi()
        off.offered = false
        let switchedOff = await controller(off)
        await switchedOff.requestArm(.load)
        XCTAssertTrue(off.sent.isEmpty)
        let engineer = AirApi()
        engineer.permissions = #"["read","inhibit"]"#
        let station = await controller(engineer)
        await station.requestArm(.load)
        await station.stopEmission()
        XCTAssertEqual(engineer.actions, ["transmitter.stop"])
        let viewer = AirApi()
        viewer.permissions = #"["read"]"#
        let looking = await controller(viewer)
        XCTAssertFalse(looking.mayStop)
        await looking.stopEmission()
        let typed = await controller(viewer, signedIn: false)
        XCTAssertFalse(typed.mayStop)
        await typed.stopEmission()
        XCTAssertTrue(viewer.sent.isEmpty)
    }

    func testAStopThatOvertakesAnOrderIsAskedAgain() async throws {
        let api = AirApi()
        let station = await controller(api)
        api.holdArm = true
        let arm = Task { await station.requestArm(.load) }
        for _ in 0..<10_000 where api.held == nil { await Task.yield() }
        let held = try XCTUnwrap(api.held)
        XCTAssertEqual(station.lastOrder?.phase, .requested)
        XCTAssertFalse(station.canArm())
        XCTAssertTrue(station.stopShown)
        await station.stopEmission()
        held.resume()
        await arm.value
        XCTAssertEqual(api.actions, ["transmitter.arm", "transmitter.stop", "transmitter.stop"])
    }

    func testAConfirmationTheStateNoLongerShowsIsNotRepeated() {
        func view(_ state: String, _ kind: String) -> Phase? {
            airOf(parsed(#"{"canonical_state":"\#(state)","tx_request":{"kind":"\#(kind)","status":"CONFIRMED"}}"#), bootId: "b").order?.phase
        }
        XCTAssertEqual(view("ARMED_MUTED", "arm"), .confirmed)
        XCTAssertEqual(view("TX_ACTIVE", "activate"), .confirmed)
        XCTAssertEqual(view("DISARMED_READY", "arm"), .unconfirmed)
        XCTAssertEqual(view("ARMED_MUTED", "activate"), .unconfirmed)
        XCTAssertNil(airOf(parsed(#"{"canonical_state":"DISARMED_READY"\#(armed)}"#), bootId: "b").arming)
    }
}
