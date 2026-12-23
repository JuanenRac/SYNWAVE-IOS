// =============================================================================
// SYNWAVE - AccountTests.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The account, the remembered sign-in, the saved servers and what each role may ask.

import XCTest
@testable import SynwaveCore

final class MemoryStore: SecretStore {
    var values: [String: String] = [:]
    func get(_ key: String) -> String? { values[key] }
    func put(_ key: String, _ value: String) { values[key] = value }
    func remove(_ key: String) { values[key] = nil }
}

private let target = Target(base: "https://192.0.2.10:443")

private final class FakeApi: ServerApi {
    var role: String
    var loginAnswer: Login?
    var status = UpdateStatus(enabled: true, github: true, upload: true, programs: [Program(id: "server", installed: "0.0.1", canRestore: false)])
    var failure: Answered<Bool>?
    /// What a first step answers; nil is a server that acts on it.
    var confirmation: String?
    var asked: [String] = []
    var during: (() async -> Void)?

    init(_ role: String) { self.role = role }

    func rights(_ role: String) -> Set<Right> { role == "boss" ? Set(Right.allCases) : [] }

    func login(_ target: Target, user: String, password: String, code: String) async -> Login {
        asked.append("login \(code)")
        await during?()
        return loginAnswer ?? .ok(Session(target: target, token: "token", name: user, role: role, twoFactor: false))
    }

    func logout(_ session: Session) async { asked.append("logout") }
    func updates(_ session: Session) async -> Answered<UpdateStatus> { .ok(status) }

    func check(_ session: Session, component: String) async -> Answered<Checked> {
        asked.append("check \(component)")
        return .ok(.upToDate)
    }

    func install(_ session: Session, plan: Plan, confirmation: String?) async -> Answered<String?> {
        ordered("install \(plan.id)", confirmation)
    }

    func rollback(_ session: Session, component: String, confirmation: String?) async -> Answered<String?> {
        ordered("rollback \(component)", confirmation)
    }

    private func ordered(_ what: String, _ given: String?) -> Answered<String?> {
        asked.append(given.map { "\(what) \($0)" } ?? what)
        if case .expired? = failure { return .expired }
        return .ok(given == nil ? confirmation : nil)
    }

    func upload(_ session: Session, upload: Upload) async -> Answered<Bool> { failure ?? .ok(true) }
    func backup(_ session: Session, passphrase: String) async -> Answered<String> { .ok("{}") }
}

@MainActor
final class AccountTests: XCTestCase {
    private let store = MemoryStore()

    private func controller(_ api: FakeApi) -> AccountController { AccountController(api: api, vault: CredentialVault(store)) }

    private func signedIn(_ api: FakeApi, remember: Bool = false) async -> AccountController {
        let account = controller(api)
        await account.signIn(target, user: "maria", password: "a long password", code: "", remember: remember)
        return account
    }

    func testASignInIsRememberedOnlyWhenAskedAndTheCodeNever() async {
        let account = controller(FakeApi("boss"))
        await account.signIn(target, user: "maria", password: "a long password", code: "123456", remember: false)
        XCTAssertTrue(store.values.isEmpty)
        await account.signOut()
        await account.signIn(target, user: "maria", password: "a long password", code: "123456", remember: true)
        XCTAssertFalse(store.values.values.contains { $0.contains("123456") })
        XCTAssertEqual(account.remembered(target)?.password, "a long password")
        XCTAssertNil(account.remembered(Target(base: "https://192.0.2.99:443")))
    }

    func testARefusedSignInKeepsNothing() async {
        let api = FakeApi("boss")
        api.loginAnswer = .codeRequired
        let account = await signedIn(api, remember: true)
        XCTAssertNil(account.session)
        XCTAssertEqual(account.notice, .codeRequired)
        XCTAssertTrue(store.values.isEmpty)
    }

    func testWhatTheRoleMayNotDoIsNeverAsked() async {
        let api = FakeApi("reader")
        let account = await signedIn(api)
        await account.refreshUpdates()
        await account.check("server")
        await account.rollback("server")
        await account.install()
        await account.makeBackup("a long passphrase")
        XCTAssertEqual(api.asked, ["login "])
        XCTAssertNil(account.backup)
    }

    func testAnOrderIsSentAgainOnlyWhenConfirmedAgain() async {
        let api = FakeApi("boss")
        api.confirmation = "c1"
        let account = await signedIn(api)
        await account.install()
        XCTAssertEqual(api.asked, ["login "])
        api.status.plan = Plan(id: "p1", component: "server", version: "0.0.2", current: "0.0.1", installable: true)
        await account.refreshUpdates()
        await account.install()
        XCTAssertEqual(account.order?.confirmation, "c1")
        XCTAssertNil(account.notice)
        account.dropOrder()
        await account.confirmOrder()
        XCTAssertEqual(api.asked.last, "install p1")
        await account.install()
        await account.confirmOrder()
        XCTAssertEqual(api.asked.last, "install p1 c1")
        XCTAssertEqual(account.notice, .started)
        XCTAssertNil(account.order)
    }

    func testAnEndedSessionIsForgotten() async {
        let api = FakeApi("boss")
        let account = await signedIn(api)
        api.status.plan = Plan(id: "p1", component: "server", version: "0.0.2", current: "0.0.1", installable: true)
        await account.refreshUpdates()
        api.failure = .expired
        await account.install()
        XCTAssertNil(account.session)
        XCTAssertNil(account.updates)
        XCTAssertEqual(account.notice, .expired)
    }

    func testAnAnswerAfterSigningOutIsDropped() async {
        let api = FakeApi("boss")
        let account = controller(api)
        api.during = { await account.drop() }
        await account.signIn(target, user: "maria", password: "a long password", code: "", remember: false)
        XCTAssertNil(account.session)
        XCTAssertFalse(account.busy)
    }

    func testABackupNeedsALongPassphrase() async {
        let account = await signedIn(FakeApi("boss"))
        await account.makeBackup("short")
        XCTAssertNil(account.backup)
        await account.makeBackup("a long passphrase")
        XCTAssertNotNil(account.backup)
        await account.signOut()
        XCTAssertNil(account.backup)
    }

    func testProfilesAreKeptAndTheLastOneIsOnlyEmptied() {
        let book = ProfileBook().update(Profile(" Site ", values: ["ethernet": "radio.local"])).add().update(Profile("Lab"))
        let read = ProfileBook.decode(book.encode())
        XCTAssertEqual(read, book)
        XCTAssertEqual(read?.current.name, "Lab")
        XCTAssertEqual(read?.remove().current.name, "Site")
        XCTAssertEqual(read?.remove().remove(), ProfileBook())
        XCTAssertNil(ProfileBook.decode("nonsense"))
        var full = ProfileBook()
        for _ in 0..<20 { full = full.add() }
        XCTAssertEqual(full.profiles.count, profilesMax)
        let settings = ServerSettings(ethernetAddress: "a", screenWifiAddress: "b", fingerprint: "c", choice: .ethernet)
        XCTAssertEqual(settingsOf(profileOf("x", settings)), settings)
    }

    func testPackageNamesSayWhichProgramTheyAre() {
        XCTAssertEqual(componentOfPackage("synwave-server-1.2.3.tgz"), "server")
        XCTAssertEqual(componentOfPackage("synwave-studio-0.0.2.tgz"), "studio")
        for wrong in ["other-server-1.2.3.tgz", "synwave-server-1.2.3.zip", "synwave-server-1.2.tgz", "synwave-server-1..3.tgz"] {
            XCTAssertNil(componentOfPackage(wrong), wrong)
        }
    }

    func testOnlyTheAdministratorAndTheTechnicianHaveRightsAsTheServerSays() {
        let api = SynwaveApi(Http(FakeTransport { _ in .none(.unreachable) }))
        XCTAssertEqual(api.rights("administrator"), Set(Right.allCases))
        XCTAssertEqual(api.rights("service"), [.seeUpdates, .checkUpdates, .installUpdates])
        for role in ["viewer", "operator", "engineer", "auditor", "anything"] { XCTAssertTrue(api.rights(role).isEmpty, role) }
        XCTAssertEqual(roleKey("auditor"), "role_auditor")
        XCTAssertEqual(roleKey("root"), "role_unknown")
    }

    func testTheAnswersOfASignIn() async {
        func answer(_ status: Int, _ body: String) async -> Login {
            let api = SynwaveApi(Http(FakeTransport { _ in .got(status: status, body: body) }))
            return await api.login(target, user: "u", password: "p", code: "")
        }
        let tooMany = await answer(429, "")
        XCTAssertEqual(tooMany, .tooMany)
        let code = await answer(401, #"{"error":{"code":"UNAUTHENTICATED","details":{"reason":"code_required"}}}"#)
        XCTAssertEqual(code, .codeRequired)
        let refused = await answer(401, "")
        XCTAssertEqual(refused, .refused)
        let odd = await answer(200, "{}")
        XCTAssertEqual(odd, .unexpected)
    }

    func testAnInstallationSendsTheConfirmationOfTheServer() async {
        let transport = FakeTransport { _ in .got(status: 200, body: #"{"data":{"confirmation":{"id":"c9"}}}"#) }
        let api = SynwaveApi(Http(transport))
        let session = Session(target: target, token: "t", name: "m", role: "administrator", twoFactor: false)
        let plan = Plan(id: "p1", component: "server", version: "2", current: "1", installable: true)
        let first = await api.install(session, plan: plan, confirmation: nil)
        XCTAssertEqual(first, .ok("c9"))
        XCTAssertEqual(transport.requests.first?.payload, .json(#"{"confirm":true,"plan_id":"p1"}"#))
    }

    func testTheStateOfTheUpdates() {
        let status = statusOf(JSON.parse(
            #"{"github":true,"upload":true,"key_configured":false,"components":[{"id":"server","installed":null,"can_restore":true}],"#
                + #""plan":{"plan_id":"p","component":"server","version":"1","change":"downgrade"}}"#) ?? .null)
        XCTAssertTrue(status.enabled)
        XCTAssertFalse(status.github)
        XCTAssertFalse(status.upload)
        XCTAssertEqual(status.programs, [Program(id: "server", installed: nil, canRestore: true)])
        XCTAssertEqual(status.plan?.installable, false)
    }
}
