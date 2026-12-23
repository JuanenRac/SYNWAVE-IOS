// =============================================================================
// SYNWAVE - AppModel.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// What lasts for one run of the application: the saved servers, the theme, the account and the question to the server.

import SwiftUI
import SynwaveCore

/// Seconds of a clock that also counts while the phone sleeps.
func monotonicSeconds() -> TimeInterval { TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC)) / 1_000_000_000 }

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var book: ProfileBook
    @Published private(set) var themeSetting: String
    /// The token typed for reading, in this run of the application. It is kept in memory only.
    @Published var token = ""
    @Published private(set) var now: TimeInterval = monotonicSeconds()
    @Published private var tracker = LinkTracker()

    let strings = Strings(languageCode(Locale.preferredLanguages))
    let account: AccountController
    private let http = Http()
    private let defaults = UserDefaults.standard

    init() {
        book = UserDefaults.standard.string(forKey: "book").flatMap(ProfileBook.decode) ?? ProfileBook()
        themeSetting = themeChoice(UserDefaults.standard.string(forKey: "theme"))
        account = AccountController(api: SynwaveApi(Http()), vault: CredentialVault(KeychainStore()))
    }

    var settings: ServerSettings { settingsOf(book.current) }
    var places: [Endpoint] { endpoints(settings) }
    var view: LinkView { tracker.view(configured: !places.isEmpty, now: now) }

    func save(_ changed: ProfileBook) {
        defaults.set(changed.encode(), forKey: "book")
        // In this order, so no attempt with the old settings is taken for one with the new ones.
        book = changed
        tracker.reset()
        if let session = account.session, !places.contains(where: { $0.target == session.target }) { account.drop() }
    }

    func choose(theme: String) {
        themeSetting = themeChoice(theme)
        defaults.set(themeSetting, forKey: "theme")
    }

    /// Runs while the application is on screen: nothing is kept open in the background.
    func watchLink() async {
        while !Task.isCancelled {
            await attempt()
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }

    func tick() async {
        while !Task.isCancelled {
            now = monotonicSeconds()
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    private func attempt() async {
        let ticket = tracker.begin()
        let result = await probeAll(places) { place in
            // The session goes only to the place that gave it; anywhere else gets the token typed for reading.
            let session = account.session.flatMap { $0.target == place.target ? $0 : nil }
            // The transmitter is closed to an auditor: asked with that token, the refusal would end the session.
            let bearer = session?.role == auditorRole ? "" : session?.token ?? token
            let answer = await probe(place, token: bearer, http: http)
            if let session, case .ok(let got) = answer, got.mute == .refused, account.session == session { account.drop() }
            return answer
        }
        if Task.isCancelled { return }
        switch result {
        case .ok(let answer): tracker.succeeded(ticket, answer, now: monotonicSeconds())
        case .failed(let reason): tracker.failed(ticket, reason)
        case nil: break
        }
    }
}
