// =============================================================================
// SYNWAVE - AccountController.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The account of this run of the application and what it asks of the server. Nothing of it is written anywhere but the
// remembered sign-in, and only when the person asked. An answer that arrives after signing out is dropped.

import Combine
import Foundation

/// What the last action ended in; the raw value is the key of its words.
public enum Notice: String, Sendable {
    case codeRequired = "notice_code_required"
    case wrongLogin = "notice_wrong_login"
    case tooMany = "notice_too_many"
    case noAccounts = "notice_no_accounts"
    case unexpected = "notice_unexpected"
    case expired = "notice_expired"
    case forbidden = "notice_forbidden"
    case refused = "notice_refused"
    case unreachable = "notice_unreachable"
    case certificate = "notice_certificate"
    case noNetwork = "notice_no_network"
    case tooLarge = "notice_too_large"
    case upToDate = "notice_up_to_date"
    case planReady = "notice_plan_ready"
    case started = "notice_started"
    case done = "notice_done"
    case notOffered = "notice_not_offered"

    public init(_ lost: Lost) {
        switch lost {
        case .unreachable: self = .unreachable
        case .certificate: self = .certificate
        case .noNetwork: self = .noNetwork
        case .tooLarge: self = .tooLarge
        }
    }
}

@MainActor
public final class AccountController: ObservableObject {
    @Published public private(set) var session: Session?
    @Published public private(set) var busy = false
    @Published public private(set) var notice: Notice?
    /// The short reason the server gave, when it gave one.
    @Published public private(set) var detail = ""
    @Published public private(set) var updates: UpdateStatus?
    /// An order the server waits to hear a second time.
    @Published public private(set) var order: Order?
    /// A backup received and not yet saved to a file.
    @Published public private(set) var backup: String?

    private let api: ServerApi
    private let vault: CredentialVault
    private var epoch = 0

    public init(api: ServerApi, vault: CredentialVault) {
        self.api = api
        self.vault = vault
    }

    public var rights: Set<Right> { session.map { api.rights($0.role) } ?? [] }

    public func remembered(_ target: Target) -> StoredCredentials? { vault.load(target.base) }
    public func forget(_ target: Target) { vault.forget(target.base) }

    public func clearNotice() {
        notice = nil
        detail = ""
    }

    /// One thing at a time; nil when there was something under way or somebody signed out in the meantime.
    private func start<T>(_ ask: () async -> T) async -> T? {
        if busy { return nil }
        busy = true
        clearNotice()
        let mine = epoch
        let result = await ask()
        guard mine == epoch else { return nil }
        busy = false
        return result
    }

    public func signIn(_ target: Target, user: String, password: String, code: String, remember: Bool) async {
        guard let result = await start({ await api.login(target, user: user, password: password, code: code) }) else { return }
        switch result {
        case .ok(let made):
            session = made
            // Only what the server accepted is kept, and the one-time code never is.
            if remember { vault.save(target.base, user, password) } else { vault.forget(target.base) }
        case .codeRequired: notice = .codeRequired
        case .refused: notice = .wrongLogin
        case .tooMany: notice = .tooMany
        case .noAccounts: notice = .noAccounts
        case .unexpected: notice = .unexpected
        case .none(let lost): notice = Notice(lost)
        }
    }

    /// Forgets the session on the phone at once, and then tells the server.
    public func signOut() async {
        guard let old = session else { return }
        drop()
        await api.logout(old)
    }

    /// The session is no longer usable: the server ended it, or the server configured is another one.
    public func drop() {
        epoch += 1
        session = nil
        updates = nil
        order = nil
        backup = nil
        busy = false
        clearNotice()
    }

    private func asked<T>(_ ask: (Session) async -> Answered<T>) async -> T? {
        guard let current = session, let result = await start({ await ask(current) }) else { return nil }
        switch result {
        case .ok(let value): return value
        case .expired:
            drop()
            notice = .expired
        case .forbidden: notice = .forbidden
        case .refused(let reason):
            detail = reason
            notice = .refused
        case .none(let lost): notice = Notice(lost)
        }
        return nil
    }

    /// Reads the state again, keeping the word about the action just made.
    public func refreshUpdates(after: Notice? = nil) async {
        guard rights.contains(.seeUpdates) else { return }
        guard let status = await asked({ await api.updates($0) }) else { return }
        updates = status
        notice = after
    }

    public func check(_ component: String) async {
        guard rights.contains(.checkUpdates), updates?.github == true else { return }
        guard let found = await asked({ await api.check($0, component: component) }) else { return }
        await refreshUpdates(after: found == .upToDate ? .upToDate : .planReady)
    }

    /// Only the plan on the screen, and only when the server still offers to install it.
    public func install() async {
        guard let plan = updates?.plan, rights.contains(.installUpdates), plan.installable else { return }
        order = nil
        guard let said = await asked({ await api.install($0, plan: plan, confirmation: nil) }) else { return }
        await heard(plan.component, plan, said)
    }

    public func rollback(_ component: String) async {
        guard rights.contains(.installUpdates), updates?.programs.contains(where: { $0.id == component && $0.canRestore }) == true else { return }
        order = nil
        guard let said = await asked({ await api.rollback($0, component: component, confirmation: nil) }) else { return }
        await heard(component, nil, said)
    }

    private func heard(_ component: String, _ plan: Plan?, _ confirmation: String?) async {
        if let confirmation {
            order = Order(component: component, plan: plan, confirmation: confirmation)
        } else {
            await refreshUpdates(after: .started)
        }
    }

    /// The second step. It is sent once: after a refusal the order starts again from the first one.
    public func confirmOrder() async {
        guard let waiting = order, !busy, rights.contains(.installUpdates) else { return }
        order = nil
        let said: String?? = await asked { current in
            if let plan = waiting.plan { return await api.install(current, plan: plan, confirmation: waiting.confirmation) }
            return await api.rollback(current, component: waiting.component, confirmation: waiting.confirmation)
        }
        if said != nil { await refreshUpdates(after: .started) }
    }

    public func dropOrder() { order = nil }

    public func upload(_ upload: Upload) async {
        guard rights.contains(.installUpdates), updates?.upload == true else { return }
        guard await asked({ await api.upload($0, upload: upload) }) != nil else { return }
        await refreshUpdates(after: .planReady)
    }

    public func makeBackup(_ passphrase: String) async {
        guard rights.contains(.backup), passphrase.count >= passphraseMin else { return }
        guard let made = await asked({ await api.backup($0, passphrase: passphrase) }) else { return }
        backup = made
    }

    public func backupSaved() { backup = nil }
}
