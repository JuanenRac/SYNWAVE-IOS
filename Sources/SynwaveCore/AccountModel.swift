// =============================================================================
// SYNWAVE - AccountModel.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// Accounts, roles, updates and backup as the application sees them, and the requests that serve them.

import Foundation

/// What an account may be offered. The server decides again on every request.
public enum Right: CaseIterable, Sendable { case seeUpdates, checkUpdates, installUpdates, backup }

/// A signed in account. `recoveryLeft` is set when it signed in with a recovery code. Kept in memory only and tied to the
/// server it was given by.
public struct Session: Equatable, Sendable {
    public let target: Target
    public let token: String
    public let name: String
    public let role: String
    public var twoFactor: Bool
    public let recoveryLeft: Int?

    public init(target: Target, token: String, name: String, role: String, twoFactor: Bool, recoveryLeft: Int? = nil) {
        self.target = target
        self.token = token
        self.name = name
        self.role = role
        self.twoFactor = twoFactor
        self.recoveryLeft = recoveryLeft
    }
}

public enum Login: Equatable, Sendable {
    case ok(Session)
    /// The password was right and the account asks for a one-time code.
    case codeRequired
    case refused
    case tooMany
    /// The server keeps no accounts.
    case noAccounts
    case unexpected
    case none(Lost)
}

/// The answer to a request of a signed in account.
public enum Answered<Value> {
    case ok(Value)
    /// The session is over.
    case expired
    case forbidden
    /// The server said no, with its own short reason.
    case refused(String)
    case none(Lost)
}

extension Answered: Equatable where Value: Equatable {}
extension Answered: Sendable where Value: Sendable {}

public struct Program: Equatable, Sendable {
    public let id: String
    public let installed: String?
    public let canRestore: Bool

    public init(id: String, installed: String?, canRestore: Bool) {
        self.id = id
        self.installed = installed
        self.canRestore = canRestore
    }
}

/// A package the server has checked and would install.
public struct Plan: Equatable, Sendable {
    public let id: String
    public let component: String
    public let version: String
    public let current: String?
    public let installable: Bool

    public init(id: String, component: String, version: String, current: String?, installable: Bool) {
        self.id = id
        self.component = component
        self.version = version
        self.current = current
        self.installable = installable
    }
}

/// What the server says about updates. Anything it does not say is off.
public struct UpdateStatus: Equatable, Sendable {
    public var enabled: Bool
    public var github: Bool
    public var upload: Bool
    public var busy: Bool
    public var programs: [Program]
    public var plan: Plan?
    public var report: String?

    public init(
        enabled: Bool, github: Bool = false, upload: Bool = false, busy: Bool = false, programs: [Program] = [],
        plan: Plan? = nil, report: String? = nil
    ) {
        self.enabled = enabled
        self.github = github
        self.upload = upload
        self.busy = busy
        self.programs = programs
        self.plan = plan
        self.report = report
    }
}

public enum Checked: Equatable, Sendable { case planReady, upToDate }

/// An installation (`plan`) or a return (`plan` nil) that the server has heard once and waits to hear again.
public struct Order: Equatable, Sendable {
    public let component: String
    public let plan: Plan?
    public let confirmation: String
}

/// A package and its signature as chosen on the phone.
public struct Upload: Equatable, Sendable {
    public let component: String
    public let fileName: String
    public let signature: String
    public let file: URL

    public init(component: String, fileName: String, signature: String, file: URL) {
        self.component = component
        self.fileName = fileName
        self.signature = signature
        self.file = file
    }
}

public let packageMaxBytes = 100 * 1024 * 1024
public let signatureMaxBytes = 4_096
public let passphraseMin = 12
public let backupMaxBytes = 8 * 1024 * 1024
public let systemPrefix = "synwave"

/// The program a package is for, from its name; nil when it is not a package of this system.
public func componentOfPackage(_ fileName: String, system: String = systemPrefix) -> String? {
    for component in ["server", "studio"] {
        let start = "\(system)-\(component)-"
        guard fileName.hasPrefix(start), fileName.hasSuffix(".tgz") else { continue }
        let version = fileName.dropFirst(start.count).dropLast(4).split(separator: ".", omittingEmptySubsequences: false)
        if version.count == 3, version.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }) { return component }
    }
    return nil
}

/// The language key of a role; one this version does not know is called unknown.
public func roleKey(_ role: String) -> String {
    ["viewer", "operator", "engineer", "service", "administrator", "auditor"].contains(role) ? "role_" + role : "role_unknown"
}

public protocol ServerApi {
    func rights(_ role: String) -> Set<Right>
    func login(_ target: Target, user: String, password: String, code: String) async -> Login
    func logout(_ session: Session) async
    func updates(_ session: Session) async -> Answered<UpdateStatus>
    func check(_ session: Session, component: String) async -> Answered<Checked>
    /// The two steps of an installation. Without `confirmation` nothing changes and the answer is the identifier to
    /// repeat the order with; nil means the order was taken.
    func install(_ session: Session, plan: Plan, confirmation: String?) async -> Answered<String?>
    /// Going back, in the same two steps as `install`.
    func rollback(_ session: Session, component: String, confirmation: String?) async -> Answered<String?>
    func upload(_ session: Session, upload: Upload) async -> Answered<Bool>
    /// The encrypted file, as text.
    func backup(_ session: Session, passphrase: String) async -> Answered<String>
}

/// The role that reads the audit and nothing else: the transmitter and every other route are closed to it.
public let auditorRole = "auditor"
