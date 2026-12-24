// =============================================================================
// SYNWAVE - Station.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// What SYNWAVE-SERVER says about the station. Nothing here talks to the network.

import Foundation

/// The permissions of the server, as `GET /api/v1/me` names them.
public enum Permission {
    public static let read = "read"
    public static let acknowledge = "acknowledge"
    public static let configure = "configure"
    public static let inhibit = "inhibit"
    public static let clearFault = "clear_fault"
    public static let audit = "audit"
    public static let programme = "programme"
    public static let arm = "arm"
    public static let transmit = "transmit"
}

public let announcementKinds = [
    "road_traffic", "transport", "warning", "news", "weather", "event", "special_event", "programme_information", "sport", "financial",
]

/// The programme fields with a text, and how long each may be.
public let textLimits: [(name: String, limit: Int)] = [
    ("service_label", 16), ("short_label", 8), ("radiotext", 64), ("dls", 128), ("audio_source", 32),
]

/// The programme as the screen groups it.
public let audioFields = ["audio_source", "announcements"]
public let dabFields = ["service_label", "short_label", "dls"]
public let rdsFields = ["radiotext"]

/// The conditions to transmit, in the order of the contract; the server sends those not met.
public let txConditions = [
    "TX_REQUEST", "SYSTEM_READY", "CONFIG_VALID", "SIGNAL_READY", "FPGA_READY", "DAC_READY", "CLOCKS_VALID", "REFERENCE_OK", "PA_READY",
    "COOLING_OK", "RF_PATH_VALID", "WATCHDOG_OK", "INTERLOCK_OK", "NO_LATCHED_FAULT",
]

public struct Me: Equatable, Sendable {
    public let actor: String
    public let role: String
    public let permissions: Set<String>
}

public func meOf(_ data: JSON) -> Me {
    Me(actor: data["actor"].text, role: data["role"].text, permissions: Set(data["permissions"].strings))
}

/// The transmitter as last read. The RF condition and the rest are only shown while the reading is fresh.
public struct StationState: Equatable, Sendable {
    public let health: String
    public let state: String
    public let rfCondition: String
    public let blockers: [String]
    public let generation: Int64
    public let simulated: Bool
    public let mute: Mute
    public let reference: String?
    public let localOnly: String?
    /// The canonical state; empty with a server that does not say it.
    public let canonical: String
    /// The server counts the time without a time reference.
    public let referenceLost: Bool
}

public func stationOf(_ data: JSON) -> StationState {
    let transmitter = data["transmitter"]
    let reference = transmitter["reference"]
    let lock = transmitter["local_only"]
    var localOnly: String?
    // A lock that cannot be read is taken as set.
    if lock.object != nil { localOnly = !lock["readable"].flag ? "UNREADABLE" : lock["locked"].flag ? "SET" : "OFF" }
    return StationState(
        health: data.has("health") ? data["health"].text : "UNKNOWN",
        state: transmitter["state"].text,
        rfCondition: transmitter.has("rf_condition") ? transmitter["rf_condition"].text : "UNKNOWN",
        blockers: transmitter["blockers"].strings,
        generation: data["config_generation"].long,
        simulated: data["simulated"].flag,
        mute: muteOf(transmitter),
        reference: reference.object == nil ? nil : reference["source"].textOrNil ?? "UNKNOWN",
        localOnly: localOnly,
        canonical: transmitter["canonical_state"].text,
        referenceLost: reference["lost_at"].textOrNil != nil)
}

public struct Reading: Equatable, Sendable {
    public let metric: String
    public let value: String?
    public let unit: String
    public let quality: String
}

public func readingsOf(_ data: JSON) -> [Reading] {
    data["readings"].array.map {
        Reading(metric: $0["metric_id"].text, value: $0["value"].textOrNil, unit: $0["unit"].text, quality: $0["quality"].text)
    }
}

public struct Alarm: Equatable, Sendable, Identifiable {
    public var id: String
    public var code: String
    public var severity: String
    public var startedAt: String
    public var active: Bool
    public var latched: Bool
    public var acknowledgedBy: String?
    /// For a closed alarm, when it was closed.
    public var updatedAt: String

    public init(
        id: String, code: String, severity: String, startedAt: String, active: Bool, latched: Bool, acknowledgedBy: String?,
        updatedAt: String = ""
    ) {
        self.id = id
        self.code = code
        self.severity = severity
        self.startedAt = startedAt
        self.active = active
        self.latched = latched
        self.acknowledgedBy = acknowledgedBy
        self.updatedAt = updatedAt
    }
}

private let severityRank = ["INFO", "WARNING", "ERROR", "CRITICAL"]

/// Active alarms first, the most severe and newest at the top; then the closed ones.
public func alarmsOf(_ data: JSON) -> [Alarm] {
    data["alarms"].array.map {
        Alarm(
            id: $0["alarm_id"].text, code: $0["code"].text, severity: $0["severity"].text, startedAt: $0["started_at"].text,
            active: $0["active"].flag, latched: $0["latched"].flag, acknowledgedBy: $0["acknowledged_by"].textOrNil,
            updatedAt: $0["updated_at"].text)
    }.sorted { a, b in
        if a.active != b.active { return a.active }
        let left = severityRank.firstIndex(of: a.severity) ?? -1
        let right = severityRank.firstIndex(of: b.severity) ?? -1
        if left != right { return left > right }
        return a.startedAt > b.startedAt
    }
}

/// Remembers which alarms have been seen since the readings of one server began.
public struct NewAlarms {
    private var seen: Set<String>?

    public init() {}

    /// The alarms to tell about. `read` is false while nothing has been read: what was known is dropped.
    public mutating func take(read: Bool, alarms: [Alarm]) -> [Alarm] {
        guard read else {
            seen = nil
            return []
        }
        guard var known = seen else {
            seen = Set(alarms.map(\.id))
            return []
        }
        let news = alarms.filter {
            known.insert($0.id).inserted && $0.active && $0.acknowledgedBy == nil && ($0.severity == "ERROR" || $0.severity == "CRITICAL")
        }
        seen = known
        return news
    }
}

public struct StationEvent: Equatable, Sendable, Identifiable {
    public let sequence: Int64
    public let time: String
    public let severity: String
    public let type: String
    public var id: Int64 { sequence }
}

public func eventsOf(_ data: JSON) -> [StationEvent] {
    let events = data["events"].array.map {
        StationEvent(sequence: $0["sequence"].long, time: $0["timestamp_utc"].text, severity: $0["severity"].text, type: $0["event_type"].text)
    }
    return Array(events.sorted { $0.sequence > $1.sequence }.prefix(50))
}

/// The programme fields that are set, each as text; the announcements are a list of names.
public struct Fields: Equatable, Sendable {
    public var texts: [String: String]
    public var announcements: [String]

    public init(texts: [String: String] = [:], announcements: [String] = []) {
        self.texts = texts
        self.announcements = announcements
    }

    public var isEmpty: Bool { texts.isEmpty && announcements.isEmpty }

    /// An absent field is left to the timetable, so nothing empty is sent.
    public var json: JSON {
        var out: [String: JSON] = [:]
        for (name, value) in texts where !value.isEmpty { out[name] = .string(value) }
        if !announcements.isEmpty { out["announcements"] = .array(announcementKinds.filter(announcements.contains).map(JSON.string)) }
        return .object(out)
    }
}

public func fieldsOf(_ data: JSON) -> Fields {
    var texts: [String: String] = [:]
    for (name, _) in textLimits { texts[name] = data[name].textOrNil }
    return Fields(texts: texts, announcements: data["announcements"].strings)
}

public struct ManualOverride: Equatable, Sendable {
    public let actor: String
    public let until: String?
}

public struct Programme: Equatable, Sendable {
    public let zone: String
    public let localNow: String
    public let inForce: Fields
    public let override: ManualOverride?
    public let nextAt: String?
    public let next: Fields
}

private func readable(_ time: String) -> String { time.replacingOccurrences(of: "T", with: " ") }

public func programmeOf(_ data: JSON) -> Programme {
    let next = data["next"]
    let manual = data["override"]
    return Programme(
        zone: data["time_zone"].text,
        localNow: readable(data["now_local"].text),
        inForce: fieldsOf(data["programme"]),
        override: manual.object == nil ? nil : ManualOverride(actor: manual["actor"].text, until: manual["until"].textOrNil),
        nextAt: next["local"].textOrNil.map(readable),
        next: fieldsOf(next["programme"]))
}

public struct ProgrammeChange: Equatable, Sendable {
    public let local: String
    public let fields: Fields
}

public func previewOf(_ data: JSON) -> [ProgrammeChange] {
    data["changes"].array.map { ProgrammeChange(local: readable($0["local"].text), fields: fieldsOf($0["programme"])) }
}

public let weekly = "weekly"
public let oneOffEvents = "events"
public let defaultsKind = "defaults"
public let entriesMax = 100

/// A weekly entry (`days` not empty), a one-off event, or with the defaults kind the defaults and the time zone.
public struct Entry: Equatable, Sendable {
    public var kind: String
    public var id: String
    public var name: String
    public var days: [Int]
    public var start: String
    public var end: String
    public var fields: Fields
    public var zone: String

    public init(
        kind: String, id: String, name: String = "", days: [Int] = [], start: String = "", end: String = "",
        fields: Fields = Fields(), zone: String = ""
    ) {
        self.kind = kind
        self.id = id
        self.name = name
        self.days = days
        self.start = start
        self.end = end
        self.fields = fields
        self.zone = zone
    }
}

private func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

/// The timetable exactly as the server holds it, so that an edit sends back everything it does not touch.
public struct Timetable: Equatable, Sendable {
    public let revision: Int64
    public let json: JSON

    public func entries(_ kind: String) -> [Entry] {
        json[kind].array.map {
            Entry(
                kind: kind, id: $0["id"].text, name: $0["name"].text, days: $0["days"].array.map(\.integer),
                start: $0["start"].text, end: $0["end"].text, fields: fieldsOf($0["changes"]))
        }
    }

    public var defaults: Entry {
        Entry(kind: defaultsKind, id: defaultsKind, fields: fieldsOf(json["defaults"]), zone: json["time_zone"].text)
    }

    /// The whole timetable with `entry` put in place of the one of its identifier, added, or with `remove` taken out.
    public func with(_ entry: Entry, remove: Bool = false) -> JSON {
        if entry.kind == defaultsKind {
            return json.setting("time_zone", .string(trimmed(entry.zone))).setting("defaults", entry.fields.json)
        }
        var made: [String: JSON] = [
            "id": .string(entry.id), "name": .string(trimmed(entry.name)), "start": .string(trimmed(entry.start)),
            "end": .string(trimmed(entry.end)), "changes": entry.fields.json,
        ]
        if entry.kind == weekly { made["days"] = .array(entry.days.sorted().map { .int(Int64($0)) }) }
        var out: [JSON] = []
        var found = false
        for item in json[entry.kind].array {
            if item["id"].text != entry.id {
                out.append(item)
            } else {
                found = true
                if !remove { out.append(.object(made)) }
            }
        }
        if !found && !remove { out.append(.object(made)) }
        return json.setting(entry.kind, .array(out))
    }
}

public func timetableOf(_ data: JSON) -> Timetable {
    Timetable(revision: data["revision"].long, json: data["timetable"].object == nil ? .object([:]) : data["timetable"])
}

private func matches(_ text: String, _ pattern: String) -> Bool {
    text.range(of: "^(?:\(pattern))$", options: .regularExpression) != nil
}

private let clockPattern = "([01][0-9]|2[0-3]):[0-5][0-9]"
private let localTimePattern = "[0-9]{4}-[0-9]{2}-[0-9]{2}T([01][0-9]|2[0-3]):[0-5][0-9]"

/// What can be told before sending; the server judges the rest, the overlaps among it.
public func isComplete(_ entry: Entry) -> Bool {
    switch entry.kind {
    case weekly:
        return !trimmed(entry.name).isEmpty && !entry.days.isEmpty && matches(trimmed(entry.start), clockPattern)
            && (matches(trimmed(entry.end), clockPattern) || trimmed(entry.end) == "24:00")
    case oneOffEvents:
        return !trimmed(entry.name).isEmpty && matches(trimmed(entry.start), localTimePattern) && matches(trimmed(entry.end), localTimePattern)
    default:
        return !trimmed(entry.zone).isEmpty
    }
}

public struct RuleLine: Equatable, Sendable {
    public let rule: String
    public let result: String
}

public struct ConfigTransaction: Equatable, Sendable {
    public let id: String
    public let state: String
    public let baseGeneration: Int64
    public let targetGeneration: Int64
    public let report: [RuleLine]
}

public func transactionOf(_ data: JSON) -> ConfigTransaction {
    ConfigTransaction(
        id: data["txn_id"].text, state: data["state"].text, baseGeneration: data["base_generation"].long,
        targetGeneration: data["target_generation"].long,
        report: data["report"].array.map { RuleLine(rule: $0["rule"].text, result: $0["result"].text) })
}

/// The steps the server accepts from each state; a commit also has its guards, which only the server can judge.
public func stepsFor(_ state: String) -> [String] {
    switch state {
    case "CREATED": return ["stage", "abort"]
    case "STAGED": return ["validate", "abort"]
    case "VALIDATED": return ["prepare", "abort"]
    case "PREPARED": return ["commit", "abort"]
    default: return []
    }
}

public enum SettingType: String, CaseIterable, Sendable { case number = "NUMBER", text = "TEXT", boolean = "BOOLEAN" }

public struct SettingRow: Equatable, Sendable, Identifiable {
    public let id = UUID()
    public var name: String
    public var type: SettingType
    public var value: String

    public init(name: String = "", type: SettingType = .number, value: String = "") {
        self.name = name
        self.type = type
        self.value = value
    }
}

public let settingsMax = 64

/// The settings of the rows, or nil when a name or a value is not accepted by the server.
public func settingsFrom(_ rows: [SettingRow]) -> [String: JSON]? {
    if rows.isEmpty || rows.count > settingsMax { return nil }
    var out: [String: JSON] = [:]
    for row in rows {
        guard matches(row.name, "[a-z][a-z0-9_.]{0,63}"), !row.name.contains("\n"), out[row.name] == nil else { return nil }
        switch row.type {
        case .number:
            let text = trimmed(row.value)
            guard text.allSatisfy({ "+-.0123456789eE".contains($0) }), let number = Double(text), number.isFinite else { return nil }
            out[row.name] = Int64(text).map(JSON.int) ?? .double(number)
        case .boolean:
            guard row.value == "true" || row.value == "false" else { return nil }
            out[row.name] = .bool(row.value == "true")
        case .text:
            guard row.value.count <= 256 else { return nil }
            out[row.name] = .string(row.value)
        }
    }
    return out
}

public struct SettingValue: Equatable, Sendable, Identifiable {
    public let name: String
    public let value: String
    public var id: String { name }
}

public func currentSettingsOf(_ data: JSON) -> [SettingValue] {
    (data["settings"].object ?? [:]).sorted { $0.key < $1.key }.map { SettingValue(name: $0.key, value: $0.value.text) }
}

public struct SystemInfo: Equatable, Sendable {
    public let version: String
    public let health: String
    public let activeAlarms: Int
    public let criticalAlarms: Int
    public let platform: String
    public let uptimeSeconds: Int64
    public let freeMemory: Int64
    public let totalMemory: Int64
    public let freeDisk: Int64?
    public let mqttConnected: Bool?
    public let restartAvailable: Bool
}

public func systemInfoOf(_ data: JSON) -> SystemInfo {
    let memory = data["memory"]
    let mqtt = data["mqtt"]
    return SystemInfo(
        version: data["version"].text, health: data["health"].text, activeAlarms: data["active_alarms"].integer,
        criticalAlarms: data["critical_alarms"].integer,
        platform: trimmed(data["platform"].text + " " + data["arch"].text), uptimeSeconds: data["uptime_s"].long,
        freeMemory: memory["free_bytes"].long, totalMemory: memory["total_bytes"].long,
        freeDisk: data["data"]["disk"]["free_bytes"].longOrNil,
        mqttConnected: mqtt["configured"].flag ? mqtt["connected"].flag : nil,
        restartAvailable: data["restart_available"].flag)
}

public func logLinesOf(_ data: JSON) -> [String] {
    data["entries"].array.map { "\($0["timestamp_utc"].text) \($0["level"].text.uppercased()) \($0["message"].text)" }
}

public func auditOf(_ data: JSON) -> [String] {
    data["entries"].array.map {
        "\($0["timestamp_utc"].text) \($0["actor"].text) \($0["action"].text) \($0["target"].text) \($0["outcome"].text)"
    }
}

/// Where the hash chain of the audit breaks; `brokenAt` counts lines from 0.
public struct AuditCheck: Equatable, Sendable {
    public let intact: Bool
    public let entries: Int
    public let unsealed: Int
    public let brokenAt: Int?
}

/// An answer that does not say the chain is intact is not taken as intact.
public func auditCheckOf(_ data: JSON) -> AuditCheck {
    AuditCheck(
        intact: data["intact"].flag, entries: data["entries"].integer, unsealed: data["unsealed"].integer,
        brokenAt: data["broken_at"].isNull ? nil : data["broken_at"].integer)
}

/// The short reason of a refusal: the code, the reason and what holds it back, as far as the server said.
public func refusalOf(_ body: String) -> String {
    let error = JSON.parse(body)?["error"] ?? .null
    let details = error["details"]
    var parts = [error["code"].text, details["reason"].text]
    parts += details["blockers"].strings
    parts += details["problems"].array.map { problem in
        ["entry", "other", "field", "problem"].compactMap { problem[$0].textOrNil }.joined(separator: " ")
    }
    return parts.filter { !$0.isEmpty }.joined(separator: ", ")
}
