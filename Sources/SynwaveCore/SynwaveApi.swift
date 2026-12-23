// =============================================================================
// SYNWAVE - SynwaveApi.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The accounts, updates and backup of SYNWAVE-SERVER.

import Foundation

private let updateRoute = "/api/admin/update"
private let downloadTimeout: TimeInterval = 180

/// The short reason of a refusal, or its code.
private func reason(_ body: String) -> String {
    let error = JSON.parse(body)?["error"] ?? .null
    return error["details"]["reason"].textOrNil ?? error["code"].text
}

public func statusOf(_ data: JSON) -> UpdateStatus {
    let github = data["github"].flag
    let upload = data["upload"].flag
    let keyed = data["key_configured"].flag
    let programs = data["components"].array.filter { $0.object != nil }
        .map { Program(id: $0["id"].text, installed: $0["installed"].textOrNil, canRestore: $0["can_restore"].flag) }
    var plan: Plan?
    let found = data["plan"]
    if found.object != nil {
        let change = found["change"].text
        // A step back is left to the console on the machine: the phone does not offer it.
        plan = Plan(
            id: found["plan_id"].text, component: found["component"].text, version: found["version"].text,
            current: found["installed"].textOrNil, installable: change == "install" || change == "upgrade")
    }
    let last = data["report"]
    let report = last.object == nil ? nil : ["action", "component", "version", "state"].compactMap { last[$0].textOrNil }.joined(separator: " ")
    return UpdateStatus(
        enabled: github || upload, github: github && keyed, upload: upload && keyed, busy: data["busy"].flag,
        programs: programs, plan: plan, report: report)
}

public struct SynwaveApi: ServerApi {
    private let http: Http

    public init(_ http: Http) { self.http = http }

    public func rights(_ role: String) -> Set<Right> {
        switch role {
        case "administrator": return Set(Right.allCases)
        // The technician looks after the programs, not after the accounts and their copy.
        case "service": return [.seeUpdates, .checkUpdates, .installUpdates]
        default: return []
        }
    }

    public func login(_ target: Target, user: String, password: String, code: String) async -> Login {
        var body: [String: JSON] = ["user": .string(user), "password": .string(password)]
        if !code.isEmpty { body["code"] = .string(code) }
        let reply = await http.send(HttpRequest(target: target, method: "POST", route: "/api/auth/login", payload: .json(JSON.object(body).encoded)))
        switch reply {
        case .none(let lost): return .none(lost)
        case .got(429, _): return .tooMany
        case .got(401, let text): return reason(text) == "code_required" ? .codeRequired : .refused
        case .got(let status, let text):
            guard status == 200, let data = JSON.parse(text)?["data"], data.object != nil, let token = data["token"].textOrNil else {
                return .unexpected
            }
            var session = Session(
                target: target, token: token, name: data["actor"].text, role: data["role"].text, twoFactor: false,
                recoveryLeft: data.has("recovery_codes_left") ? data["recovery_codes_left"].integer : nil)
            if case .ok(let two) = await call(session, "GET", "/api/auth/account", read: { $0["two_factor"].flag }) { session.twoFactor = two }
            return .ok(session)
        }
    }

    public func logout(_ session: Session) async {
        _ = await http.send(HttpRequest(target: session.target, method: "POST", route: "/api/auth/logout", bearer: session.token, payload: .json("{}")))
    }

    public func updates(_ session: Session) async -> Answered<UpdateStatus> {
        await call(session, "GET", updateRoute, read: statusOf)
    }

    public func check(_ session: Session, component: String) async -> Answered<Checked> {
        let body = JSON.object(["component": .string(component)]).encoded
        return await call(session, "POST", updateRoute + "/github", payload: .json(body), timeout: downloadTimeout) {
            $0["plan"]["change"].text == "same" ? Checked.upToDate : Checked.planReady
        }
    }

    public func install(_ session: Session, plan: Plan, confirmation: String?) async -> Answered<String?> {
        await order(session, "install", ["plan_id": .string(plan.id)], confirmation)
    }

    public func rollback(_ session: Session, component: String, confirmation: String?) async -> Answered<String?> {
        await order(session, "rollback", ["component": .string(component)], confirmation)
    }

    private func order(_ session: Session, _ action: String, _ fields: [String: JSON], _ confirmation: String?) async -> Answered<String?> {
        var body = fields
        body["confirm"] = .bool(true)
        if let confirmation { body["confirmation"] = .string(confirmation) }
        return await call(session, "POST", updateRoute + "/" + action, payload: .json(JSON.object(body).encoded)) {
            $0["confirmation"]["id"].textOrNil
        }
    }

    public func upload(_ session: Session, upload: Upload) async -> Answered<Bool> {
        await call(
            session, "POST", updateRoute + "/upload", payload: .file(upload.file),
            headers: ["X-Synwave-File": upload.fileName, "X-Synwave-Signature": upload.signature], timeout: downloadTimeout) { _ in true }
    }

    public func backup(_ session: Session, passphrase: String) async -> Answered<String> {
        let body = JSON.object(["passphrase": .string(passphrase)]).encoded
        return await call(session, "POST", "/api/admin/backup", payload: .json(body), limit: backupMaxBytes) { $0.encoded }
    }

    private func call<T>(
        _ session: Session, _ method: String, _ route: String, payload: Payload? = nil, headers: [String: String] = [:],
        timeout: TimeInterval = 30, limit: Int = 65_536, read: (JSON) -> T
    ) async -> Answered<T> {
        let reply = await http.send(HttpRequest(
            target: session.target, method: method, route: route, bearer: session.token, payload: payload,
            headers: headers, limit: limit, timeout: timeout))
        switch reply {
        case .none(let lost): return .none(lost)
        case .got(401, _): return .expired
        case .got(403, _): return .forbidden
        case .got(let status, let text):
            guard (200..<300).contains(status) else { return .refused(reason(text)) }
            guard let data = JSON.parse(text)?["data"], data.object != nil else { return .refused("") }
            return .ok(read(data))
        }
    }
}
