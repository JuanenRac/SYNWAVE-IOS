// =============================================================================
// SYNWAVE - Stations.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The DAB+ streaming stations of the server computer, only read and heard: they are added and changed in SYNWAVE-STUDIO.
// Nothing here talks to the network and nothing leads to a transmission.


import Foundation

/// Left and right, peak and RMS in dBFS; nil is a level the service does not give.
public struct Levels: Equatable, Sendable {
    public let peakLeft: Double?
    public let peakRight: Double?
    public let rmsLeft: Double?
    public let rmsRight: Double?
}

public struct StationWarning: Equatable, Sendable {
    public let code: String
    public let severity: String
    public let station: Int?
}

/// `source` is what feeds the multiplex: main, backup, file, silence or off. `dls` is the text on the receiver.
public struct StreamStation: Equatable, Sendable, Identifiable {
    public let id: Int
    public let name: String
    public let label: String
    public let serviceId: String
    public let bitrateKbps: String?
    public let source: String
    public let title: String
    public let dls: String
    public let levels: Levels?
    public let alarms: [StationWarning]
}

public struct StationsReport: Equatable, Sendable {
    public let channel: String
    public let encoder: String
    public let ensembleId: String
    public let ensembleLabel: String
    public let capacityUsed: String?
    public let capacityTotal: String?
    public let chainState: String?
    public let chainFrames: String?
    public let alarms: [StationWarning]
    public let stations: [StreamStation]
}

/// `enabled` is false when the server has no station service set up.
public struct StationsView: Equatable, Sendable {
    public let enabled: Bool
    public let report: StationsReport?
}

private func decibels(_ value: JSON) -> Double? {
    switch value {
    case .int(let number): return Double(number)
    case .double(let number): return number
    default: return nil
    }
}

private func warnings(_ data: JSON) -> [StationWarning] {
    data["alarms"].array.map {
        StationWarning(code: $0["code"].text, severity: $0["severity"].text, station: $0["station"].longOrNil.map { Int($0) })
    }
}

public func stationsOf(_ data: JSON) -> StationsView {
    var report: StationsReport?
    let all = data["report"]
    if all.object != nil {
        let stations = all["stations"].array.map { one -> StreamStation in
            var levels: Levels?
            let meter = one["levels"]
            if meter.object != nil {
                levels = Levels(
                    peakLeft: decibels(meter["peak_l"]), peakRight: decibels(meter["peak_r"]), rmsLeft: decibels(meter["rms_l"]),
                    rmsRight: decibels(meter["rms_r"]))
            }
            return StreamStation(
                id: one["id"].integer, name: one["name"].text, label: one["label"].text, serviceId: one["sid"].text,
                bitrateKbps: one["bitrate_kbps"].textOrNil, source: one["on_air"].textOrNil ?? "off", title: one["title"].text,
                dls: one["label_on_air"].text, levels: levels, alarms: warnings(one))
        }
        report = StationsReport(
            channel: all["channel"].text, encoder: all["encoder"].text, ensembleId: all["ensemble"]["id"].text,
            ensembleLabel: all["ensemble"]["label"].text, capacityUsed: all["capacity"]["used"].textOrNil,
            capacityTotal: all["capacity"]["total"].textOrNil, chainState: all["chain"]["state"].textOrNil,
            chainFrames: all["chain"]["frames"].textOrNil, alarms: warnings(all), stations: stations)
    }
    return StationsView(enabled: data["enabled"].flag, report: report)
}

/// The levels a meter may draw: none once the reading has stopped arriving, so an old one is never shown as live.
public func shownLevels(_ station: StreamStation, fresh: Bool) -> Levels? { fresh ? station.levels : nil }

/// The bottom of the level meters.
public let meterFloorDb = -60.0

/// From here up a meter turns amber, and from here up red, as in SYNWAVE-STUDIO.
public let meterAmberDb = -18.0
public let meterRedDb = -6.0

/// The numbers under the meters.
public let meterMarks = [-60, -40, -18, -6, 0]

private let holdSeconds = 1.5
private let fallDbPerSecond = 20.0

/// The highest recent peak: it stays for a moment and then falls. No level, no mark.
public struct PeakHold: Sendable {
    private var held: Double?
    private var since: TimeInterval = 0

    public init() {}

    public mutating func next(_ peak: Double?, at: TimeInterval) -> Double? {
        guard let peak else {
            held = nil
            return nil
        }
        if let held {
            let old = held - fallDbPerSecond * max(0, at - since - holdSeconds)
            if peak < old { return old }
        }
        held = peak
        since = at
        return peak
    }
}

/// Where a level stands on a meter, from 0 to 1.
public func meterFill(_ db: Double?) -> Double {
    guard let db else { return 0 }
    return min(max((db - meterFloorDb) / -meterFloorDb, 0), 1)
}

/// The audio of a station as the server sends it: signed 16 bit, little endian, 48 kHz, two channels.
public let audioRate = 48_000.0

/// Cuts what arrives into whole frames, one array per channel, and keeps the rest for the next piece, so the channels never swap.
public struct FrameCutter: Sendable {
    private var kept: [UInt8] = []

    public init() {}

    public mutating func cut(_ piece: Data) -> (left: [Float], right: [Float]) {
        kept.append(contentsOf: piece)
        let count = kept.count / 4
        var left = [Float](repeating: 0, count: count)
        var right = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let at = index * 4
            left[index] = Float(Int16(bitPattern: UInt16(kept[at]) | UInt16(kept[at + 1]) << 8)) / 32768
            right[index] = Float(Int16(bitPattern: UInt16(kept[at + 2]) | UInt16(kept[at + 3]) << 8)) / 32768
        }
        kept.removeFirst(count * 4)
        return (left, right)
    }
}

/// Plays one station at a time. `start` answers through `ended`, once, with true when the audio could not be played.
@MainActor
public protocol StationPlayer: AnyObject {
    func start(_ target: Target, bearer: String, station: Int, ended: @escaping @MainActor (Bool) -> Void)
    func stop()
}
