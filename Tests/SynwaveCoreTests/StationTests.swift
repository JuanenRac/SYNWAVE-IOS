// =============================================================================
// SYNWAVE - StationTests.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The pages of the station: what the server says, what is sent and who may send it.

import XCTest
@testable import SynwaveCore

private let success = Envelope(.object([:]), bootId: "boot")

private func parsed(_ text: String) -> JSON { JSON.parse(text) ?? .null }

/// Answers like a server of one role, and remembers what was asked and sent.
private final class FakeStation: StationApi, @unchecked Sendable {
    var role = "operator"
    var permissions = #"["read","acknowledge","inhibit","programme"]"#
    var alarmList = "[]"
    var check: Answered<Envelope>?
    private(set) var asked: [String] = []
    private(set) var sent: [Command] = []
    private(set) var restarts = 0

    func read(_ target: Target, bearer: String, route: String) async -> Answered<Envelope> {
        asked.append(route)
        if route == "/api/v1/audit/verify", let check { return check }
        let data: String
        switch route {
        case "/api/v1/me": data = #"{"actor":"maria","role":"\#(role)","permissions":\#(permissions)}"#
        case "/api/v1/system":
            data = #"{"health":"ONLINE","config_generation":4,"simulated":true,"transmitter":{"state":"STOPPED","rf_condition":"MUTED"}}"#
        case "/api/v1/alarms": data = #"{"alarms":\#(alarmList)}"#
        default: data = "{}"
        }
        return .ok(Envelope(parsed(data), bootId: "boot"))
    }

    func send(_ target: Target, bearer: String, actor: String, command: Command) async -> Answered<Envelope> {
        sent.append(command)
        return .ok(success)
    }

    func restart(_ target: Target, bearer: String) async -> Answered<Envelope> {
        restarts += 1
        return .ok(success)
    }
}

private final class FakeClock {
    var now: TimeInterval = 0
}

@MainActor
final class StationTests: XCTestCase {
    private let clock = FakeClock()
    private let alarm = Alarm(
        id: "a1", code: "X", severity: "CRITICAL", startedAt: "2030-01-01T00:00:00Z", active: true, latched: true, acknowledgedBy: nil)

    private func access(_ host: String = "192.168.1.2", signedIn: Bool = true) -> Access {
        Access(target: Target(base: "https://\(host):443"), bearer: "t", signedIn: signedIn)
    }

    private func controller(_ api: FakeStation, signedIn: Bool = true) async -> StationController {
        let clock = clock
        let made = StationController(api: api, clock: { clock.now }, expired: {})
        made.use(access(signedIn: signedIn))
        await made.refresh(.station)
        return made
    }

    func testAnAuditorAsksOnlyForTheAudit() async {
        let api = FakeStation()
        api.role = auditorRole
        api.permissions = #"["audit"]"#
        let station = await controller(api)
        XCTAssertTrue(station.auditOnly)
        await station.refresh(.system)
        await station.watchAlarms()
        XCTAssertEqual(api.asked, ["/api/v1/me", "/api/v1/audit/events", "/api/v1/audit/verify"])
        api.check = .ok(Envelope(parsed(#"{"intact":false,"entries":4,"unsealed":1,"broken_at":2}"#), bootId: "boot"))
        await station.refresh(.system)
        XCTAssertEqual(station.auditCheck, AuditCheck(intact: false, entries: 4, unsealed: 1, brokenAt: 2))
        api.check = .refused("NOT_FOUND")
        await station.refresh(.system)
        XCTAssertNil(station.auditCheck)
        XCTAssertTrue(station.auditUnchecked)
        XCTAssertNil(station.notice)
    }

    func testACheckThatSaysNothingIsNotIntact() {
        XCTAssertEqual(auditCheckOf(.object([:])), AuditCheck(intact: false, entries: 0, unsealed: 0, brokenAt: nil))
        XCTAssertTrue(txConditions.contains("SIGNAL_READY"))
    }

    func testTheTransmitterAsTheServerSaysIt() {
        let state = stationOf(parsed(
            #"{"health":"ONLINE","config_generation":2,"transmitter":{"state":"STOPPED","rf_condition":"ACTIVE","# +
            #""blockers":["ARMED"],"mute_request":{"status":"CONFIRMED"},"local_only":{"locked":false,"readable":false}}}"#))
        // A confirmation is not repeated against the RF condition, and a lock that cannot be read is not "off".
        XCTAssertEqual(state.mute, .unconfirmed)
        XCTAssertEqual(state.localOnly, "UNREADABLE")
        XCTAssertEqual(state.blockers, ["ARMED"])
        XCTAssertNil(state.reference)
    }

    func testAnEditSendsBackTheRestOfTheTimetable() {
        let table = timetableOf(parsed(
            #"{"revision":7,"timetable":{"time_zone":"UTC","defaults":{"service_label":"One"},"# +
            #""weekly":[{"id":"a","name":"A","days":[1],"start":"08:00","end":"09:00","changes":{}}],"events":[]}}"#))
        let added = table.with(Entry(
            kind: weekly, id: "b", name: "B", days: [2, 1], start: "10:00", end: "24:00",
            fields: Fields(texts: ["dls": "x"], announcements: ["news"])))
        XCTAssertEqual(added["weekly"].array.count, 2)
        XCTAssertEqual(added["weekly"].array.last?["days"].array.map(\.integer), [1, 2])
        XCTAssertEqual(added["defaults"]["service_label"].text, "One")
        XCTAssertEqual(table.entries(weekly).count, 1)
        XCTAssertEqual(table.with(table.entries(weekly)[0], remove: true)["weekly"].array.count, 0)
        XCTAssertFalse(isComplete(Entry(kind: weekly, id: "c", name: "C", start: "10:00", end: "11:00")))
        XCTAssertTrue(isComplete(Entry(kind: oneOffEvents, id: "e", name: "E", start: "2030-06-01T20:00", end: "2030-06-01T23:00")))
    }

    func testSettingsOfTheRows() {
        let made = settingsFrom([SettingRow(name: "a.b", type: .number, value: "3"), SettingRow(name: "on", type: .boolean, value: "true")])
        XCTAssertEqual(made?["a.b"], .int(3))
        XCTAssertEqual(made?["on"], .bool(true))
        XCTAssertNil(settingsFrom([SettingRow(name: "A", type: .text, value: "x")]))
        XCTAssertNil(settingsFrom([SettingRow(name: "a", type: .number, value: "NaN")]))
        XCTAssertNil(settingsFrom([SettingRow(name: "a", type: .text, value: "1"), SettingRow(name: "a", type: .text, value: "2")]))
    }

    func testAnOrderNamesItsUserActionAndTarget() {
        let body = parsed(acknowledgeCommand("a1").body(actor: "maria", id: "id1", time: "2030-01-01T00:00:00Z"))
        XCTAssertEqual(body["action"].text, "alarm.acknowledge")
        XCTAssertEqual(body["target"].text, "a1")
        XCTAssertEqual(body["actor"].text, "maria")
        XCTAssertFalse(body.has("parameters"))
    }

    func testTheReasonOfARefusal() {
        let body = #"{"status":"error","error":{"code":"INTERLOCK_OPEN","details":{"blockers":["DISARMED"]}}}"#
        XCTAssertEqual(answer(.got(status: 423, body: body)), .refused("INTERLOCK_OPEN, DISARMED"))
        XCTAssertEqual(answer(.got(status: 401, body: "")), .expired)
        XCTAssertEqual(answer(.got(status: 404, body: "")), .refused("NOT_FOUND"))
    }

    func testOnlyWhatTheServerAllowsIsSent() async {
        let api = FakeStation()
        let station = await controller(api)
        await station.acknowledge(alarm)
        await station.clearFault(alarm)
        await station.requestMute()
        XCTAssertEqual(api.sent.map(\.action), ["alarm.acknowledge", "rf.inhibit"])
        XCTAssertFalse(station.may(Permission.configure))
        let created = await station.create([])
        XCTAssertFalse(created)
        await station.restart()
        XCTAssertEqual(api.restarts, 0)
    }

    /// The only order about RF that exists asks to take it away.
    func testNoOrderStartsATransmission() {
        XCTAssertEqual(muteCommand().action, "rf.inhibit")
        XCTAssertEqual(muteCommand().route, "/api/v1/rf/inhibit")
        XCTAssertNil(muteCommand().parameters)
    }

    func testAClosedAlarmKeepsItsTimeAndCanStillBeAcknowledged() async {
        let api = FakeStation()
        api.alarmList = #"[{"alarm_id":"a2","code":"Y","severity":"ERROR","started_at":"2030-01-01T00:00:00Z","# +
            #""updated_at":"2030-01-01T00:05:00Z","active":false,"latched":false}]"#
        let station = await controller(api)
        XCTAssertEqual(station.alarms.map(\.updatedAt), ["2030-01-01T00:05:00Z"])
        for closed in station.alarms { await station.acknowledge(closed) }
        XCTAssertEqual(api.sent.map(\.action), ["alarm.acknowledge"])
    }

    func testOnlyNewActiveUnacknowledgedErrorsAreTold() {
        var news = NewAlarms()
        var old = alarm
        old.id = "old"
        var warning = alarm
        warning.id = "w"
        warning.severity = "WARNING"
        var closed = alarm
        closed.id = "c"
        closed.active = false
        var taken = alarm
        taken.id = "t"
        taken.acknowledgedBy = "maria"
        XCTAssertTrue(news.take(read: false, alarms: []).isEmpty)
        XCTAssertTrue(news.take(read: true, alarms: [old]).isEmpty)
        XCTAssertEqual(news.take(read: true, alarms: [old, warning, closed, taken, alarm]).map(\.id), ["a1"])
        XCTAssertTrue(news.take(read: true, alarms: [old, alarm]).isEmpty)
        // Another server: what it already has is not new.
        XCTAssertTrue(news.take(read: false, alarms: []).isEmpty)
        XCTAssertTrue(news.take(read: true, alarms: [alarm]).isEmpty)
    }

    func testWatchingReadsTheAlarms() async {
        let api = FakeStation()
        let station = StationController(api: api, clock: { 0 }, expired: {})
        station.use(access(signedIn: false))
        XCTAssertFalse(station.alarmsRead)
        await station.watchAlarms()
        XCTAssertTrue(station.alarmsRead)
        station.use(nil)
        XCTAssertFalse(station.alarmsRead)
        XCTAssertTrue(station.signedOut)
    }

    func testATokenOnlyReads() async {
        let api = FakeStation()
        let station = await controller(api, signedIn: false)
        await station.requestMute()
        await station.acknowledge(alarm)
        XCTAssertTrue(api.sent.isEmpty)
        XCTAssertTrue(station.may(Permission.read))
        XCTAssertFalse(station.may(Permission.inhibit))
    }

    func testAnOldReadingHoldsOrdersButNotTheRequestToMute() async {
        let api = FakeStation()
        let station = await controller(api)
        clock.now = staleAfter + 1
        await station.acknowledge(alarm)
        XCTAssertTrue(api.sent.isEmpty)
        await station.requestMute()
        XCTAssertEqual(api.sent.map(\.action), ["rf.inhibit"])
    }

    func testAnotherServerForgetsWhatWasRead() async {
        let station = await controller(FakeStation())
        XCTAssertNotNil(station.station)
        station.use(access("192.168.1.3"))
        XCTAssertNil(station.station)
        XCTAssertNil(station.me)
    }
}
