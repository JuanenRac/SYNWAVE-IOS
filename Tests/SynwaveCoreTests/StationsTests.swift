// =============================================================================
// SYNWAVE - StationsTests.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The streaming stations: what is read, what is not filled in, and hearing one station.

import XCTest
@testable import SynwaveCore

private let report = """
{"enabled":true,"report":{"channel":"12A","encoder":"enc","ensemble":{"id":"E1C0","label":"SYNWAVE"},
"capacity":{"used":72,"total":864},"chain":{"state":"running","frames":10},
"alarms":[{"code":"BACKUP","severity":"warning","station":1},{"code":"CHAIN","severity":"critical","station":null}],
"stations":[{"id":1,"name":"One","label":"ONE","sid":"A001","bitrate_kbps":96,"on_air":"backup","title":"Song","label_on_air":"Song",
"levels":{"peak_l":-6.5,"peak_r":null,"rms_l":-20,"rms_r":null},"alarms":[{"code":"BACKUP","severity":"warning"}]},
{"id":2,"name":"Two","on_air":"off","title":"","label_on_air":"","levels":null,"alarms":[]}]}}
"""

private final class StationsFake: StationApi, @unchecked Sendable {
    var stations: Answered<Envelope> = .ok(Envelope(JSON.parse(report) ?? .null, bootId: "boot"))
    private(set) var sent = 0

    func read(_ target: Target, bearer: String, route: String) async -> Answered<Envelope> {
        if route == "/api/stations" { return stations }
        let data = route == "/api/v1/me" ? #"{"actor":"v","role":"viewer","permissions":["read"]}"# : "{}"
        return .ok(Envelope(JSON.parse(data) ?? .null, bootId: "boot"))
    }

    func send(_ target: Target, bearer: String, actor: String, command: Command) async -> Answered<Envelope> {
        sent += 1
        return .ok(Envelope(.object([:]), bootId: "boot"))
    }

    func restart(_ target: Target, bearer: String) async -> Answered<Envelope> { .ok(Envelope(.object([:]), bootId: "boot")) }
}

@MainActor
private final class FakePlayer: StationPlayer {
    var started: [Int] = []
    var stops = 0
    var ended: (@MainActor (Bool) -> Void)?

    func start(_ target: Target, bearer: String, station: Int, ended: @escaping @MainActor (Bool) -> Void) {
        started.append(station)
        self.ended = ended
    }

    func stop() { stops += 1 }
}

@MainActor
final class StationsTests: XCTestCase {
    private let api = StationsFake()
    private let player = FakePlayer()

    private func controller() async -> StationController {
        let made = StationController(api: api, clock: { 0 }, expired: {}, player: player)
        made.use(Access(target: Target(base: "https://192.168.1.2:443"), bearer: "t", signedIn: false))
        await made.refresh(.stations)
        return made
    }

    func testAMissingLevelIsNotFilledIn() throws {
        let view = stationsOf(try XCTUnwrap(JSON.parse(report)))
        let read = try XCTUnwrap(view.report)
        let one = read.stations[0]
        XCTAssertEqual(one.source, "backup")
        XCTAssertEqual(one.dls, "Song")
        XCTAssertEqual(one.levels?.peakLeft, -6.5)
        XCTAssertNil(one.levels?.peakRight)
        XCTAssertNil(read.stations[1].levels)
        XCTAssertEqual(read.alarms.map(\.station), [1, nil])
        XCTAssertEqual(read.capacityUsed, "72")
        XCTAssertEqual(meterFill(nil), 0)
        XCTAssertEqual(meterFill(-90), 0)
        XCTAssertEqual(meterFill(-30), 0.5, accuracy: 0.001)
        XCTAssertEqual(meterFill(3), 1)
    }

    func testAMeterDrawsOnlyARecentLevel() throws {
        let stations = try XCTUnwrap(stationsOf(try XCTUnwrap(JSON.parse(report))).report).stations
        XCTAssertEqual(shownLevels(stations[0], fresh: true)?.peakLeft, -6.5)
        XCTAssertNil(shownLevels(stations[0], fresh: false))
        XCTAssertNil(shownLevels(stations[1], fresh: true))
    }

    func testThePeakStaysAMomentAndThenFalls() {
        var hold = PeakHold()
        XCTAssertEqual(hold.next(-6, at: 0), -6)
        XCTAssertEqual(hold.next(-30, at: 1), -6)
        XCTAssertEqual(hold.next(-30, at: 2) ?? 0, -16, accuracy: 0.001)
        XCTAssertEqual(hold.next(-30, at: 9), -30)
        XCTAssertEqual(hold.next(-3, at: 9.1), -3)
        XCTAssertNil(hold.next(nil, at: 9.2))
    }

    func testThePageOnlyReadsAndTellsWhatItCannot() async {
        let station = await controller()
        XCTAssertEqual(station.stations?.report?.stations.count, 2)
        XCTAssertTrue(station.stationsFresh())
        api.stations = .refused("BUSY, stations_not_answering")
        await station.refresh(.stations)
        XCTAssertTrue(station.stationsSilent)
        XCTAssertFalse(station.stationsFresh())
        api.stations = .refused("NOT_FOUND")
        await station.refresh(.stations)
        XCTAssertTrue(station.stationsMissing)
        XCTAssertEqual(api.sent, 0)
    }

    func testOneStationIsHeardAndAnotherServerEndsIt() async {
        let station = await controller()
        station.listen(1)
        XCTAssertEqual(station.listening, 1)
        let first = player.ended
        station.listen(2)
        first?(true)
        XCTAssertEqual(station.listening, 2)
        XCTAssertFalse(station.listenFailed)
        station.listen(2)
        XCTAssertNil(station.listening)
        station.listen(1)
        player.ended?(true)
        XCTAssertNil(station.listening)
        XCTAssertTrue(station.listenFailed)
        station.listen(1)
        let before = player.stops
        station.use(nil)
        XCTAssertNil(station.listening)
        XCTAssertGreaterThan(player.stops, before)
        XCTAssertEqual(player.started, [1, 2, 1, 1])
    }

    func testThePiecesOfAudioAreCutIntoWholeFrames() {
        var cutter = FrameCutter()
        let first = cutter.cut(Data([0, 64, 0, 192, 5, 6]))
        XCTAssertEqual(first.left, [0.5])
        XCTAssertEqual(first.right, [-0.5])
        XCTAssertTrue(cutter.cut(Data([7])).left.isEmpty)
        XCTAssertEqual(cutter.cut(Data([8])).left.count, 1)
    }
}
