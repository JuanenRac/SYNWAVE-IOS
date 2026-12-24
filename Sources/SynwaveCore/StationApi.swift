// =============================================================================
// SYNWAVE - StationApi.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// Reads and orders of /api/v1 and of the server program. The orders that lead to a transmission are in Air.swift and are
// sent only on a person's confirmation.

import Foundation

/// The data of an answer and the start of the server that gave it.
public struct Envelope: Equatable, Sendable {
    public let data: JSON
    public let bootId: String

    public init(_ data: JSON, bootId: String) {
        self.data = data
        self.bootId = bootId
    }
}

/// An order of the command schema: who, what and on what. `parameters` is left out when there are none.
public struct Command: Equatable, Sendable {
    public let route: String
    public let action: String
    public let target: String
    public let parameters: JSON?

    init(_ route: String, _ action: String, _ target: String, _ parameters: JSON? = nil) {
        self.route = route
        self.action = action
        self.target = target
        self.parameters = parameters
    }

    public func body(actor: String, id: String, time: String) -> String {
        var body: [String: JSON] = [
            "command_id": .string(id), "actor": .string(actor), "target": .string(target), "action": .string(action),
            "timestamp_utc": .string(time),
        ]
        if let parameters { body["parameters"] = parameters }
        return JSON.object(body).encoded
    }
}

/// A text as one piece of a path or of a query.
public func segment(_ value: String) -> String {
    var allowed = CharacterSet()
    allowed.insert(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_*")
    // A dot alone or twice would be read as a step in the path.
    if value != "." && value != ".." { allowed.insert(charactersIn: ".") }
    return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
}

public func acknowledgeCommand(_ alarmId: String) -> Command {
    Command("/api/v1/alarms/\(segment(alarmId))/acknowledge", "alarm.acknowledge", alarmId)
}

public func clearFaultCommand(_ alarmId: String) -> Command {
    Command("/api/v1/maintenance/clear-fault", "fault.clear", alarmId, .object(["alarm_id": .string(alarmId)]))
}

public func muteCommand() -> Command { Command("/api/v1/rf/inhibit", "rf.inhibit", "rf") }

/// Only once a person confirmed it: a new period without the time reference, FM only. It arms and starts nothing.
public func renewHoldoverCommand() -> Command {
    Command("/api/v1/clock/holdover/renew", "holdover.renew", "clock", .object(["confirm": .bool(true)]))
}

public func timetableCommand(baseRevision: Int64, timetable: JSON) -> Command {
    Command(
        "/api/v1/programme/timetable", "programme.timetable", "programme",
        .object(["base_revision": .int(baseRevision), "timetable": timetable]))
}

public func overrideCommand(_ fields: Fields, minutes: Int?) -> Command {
    var parameters: [String: JSON] = ["changes": fields.json]
    if let minutes { parameters["minutes"] = .int(Int64(minutes)) }
    return Command("/api/v1/programme/override", "programme.override", "programme", .object(parameters))
}

public func releaseCommand() -> Command { Command("/api/v1/programme/release", "programme.release", "programme") }

public func createCommand(txnId: String, baseGeneration: Int64, settings: [String: JSON]) -> Command {
    Command(
        "/api/v1/config-transactions", "config.create", "config",
        .object(["txn_id": .string(txnId), "base_generation": .int(baseGeneration), "settings": .object(settings)]))
}

public func stepCommand(txnId: String, step: String) -> Command {
    Command("/api/v1/config-transactions/\(segment(txnId))/\(step)", "config.\(step)", txnId)
}

public func newIdentifier() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }

private let longAnswer = 1024 * 1024

public protocol StationApi {
    func read(_ target: Target, bearer: String, route: String) async -> Answered<Envelope>
    func send(_ target: Target, bearer: String, actor: String, command: Command) async -> Answered<Envelope>
    func restart(_ target: Target, bearer: String) async -> Answered<Envelope>
}

public struct ServerStationApi: StationApi {
    private let http: Http

    public init(_ http: Http) { self.http = http }

    public func read(_ target: Target, bearer: String, route: String) async -> Answered<Envelope> {
        answer(await http.send(HttpRequest(target: target, method: "GET", route: route, bearer: bearer, limit: longAnswer)))
    }

    public func send(_ target: Target, bearer: String, actor: String, command: Command) async -> Answered<Envelope> {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let body = command.body(actor: actor, id: newIdentifier(), time: format.string(from: Date()))
        return await post(target, bearer, command.route, body)
    }

    public func restart(_ target: Target, bearer: String) async -> Answered<Envelope> {
        await post(target, bearer, "/api/admin/system/restart", JSON.object(["confirm": .bool(true)]).encoded)
    }

    private func post(_ target: Target, _ bearer: String, _ route: String, _ body: String) async -> Answered<Envelope> {
        answer(await http.send(HttpRequest(
            target: target, method: "POST", route: route, bearer: bearer, payload: .json(body), limit: longAnswer)))
    }
}

/// An order answers with the command and the resource; a read with the data itself.
public func answer(_ reply: Reply) -> Answered<Envelope> {
    switch reply {
    case .none(let lost): return .none(lost)
    case .got(401, _): return .expired
    case .got(403, _): return .forbidden
    case .got(404, _): return .refused("NOT_FOUND")
    case .got(let status, let body):
        guard (200..<300).contains(status) else { return .refused(refusalOf(body)) }
        guard let json = JSON.parse(body), json["status"].text == "ok", json["data"].object != nil else { return .refused("") }
        return .ok(Envelope(json["data"], bootId: json["system_boot_id"].text))
    }
}
