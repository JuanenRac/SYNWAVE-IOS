// =============================================================================
// SYNWAVE - AppModel.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// What lasts for one run of the application: the saved servers, the theme, the account, the station pages and the
// question to the server.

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
    let station: StationController
    /// Whether the person asked for notices of new alarms.
    @Published private(set) var notify: Bool
    private var newAlarms = NewAlarms()
    private let http = Http()
    private let defaults = UserDefaults.standard

    init() {
        book = UserDefaults.standard.string(forKey: "book").flatMap(ProfileBook.decode) ?? ProfileBook()
        themeSetting = themeChoice(UserDefaults.standard.string(forKey: "theme"))
        notify = UserDefaults.standard.bool(forKey: "alarm_notices")
        let account = AccountController(api: SynwaveApi(Http()), vault: CredentialVault(KeychainStore()))
        self.account = account
        station = StationController(
            api: ServerStationApi(Http()), clock: monotonicSeconds, expired: { account.drop() }, player: PhonePlayer())
    }

    var settings: ServerSettings { settingsOf(book.current) }
    var places: [Endpoint] { endpoints(settings) }
    var view: LinkView { tracker.view(configured: !places.isEmpty, now: now) }

    /// Where the station pages ask: the signed in account, or else the address that last answered with the typed token,
    /// which only reads.
    var access: Access? {
        let list = places
        let used = list.first { $0.path == view.path } ?? list.first
        return accessOf(account.session, token: token, fallback: used?.target)
    }

    func setNotify(_ on: Bool) {
        notify = on
        defaults.set(on, forKey: "alarm_notices")
    }

    /// Runs while a station page is on the screen.
    func watch(_ topic: StationTopic) async {
        while !Task.isCancelled {
            station.use(access)
            await station.refresh(topic)
            // The level meters of the stations are read more often.
            try? await Task.sleep(nanoseconds: topic == .stations ? 1_000_000_000 : 3_000_000_000)
        }
    }

    /// Runs while the application is on screen and no station page is.
    func watchAir() async {
        while !Task.isCancelled {
            station.use(access)
            await station.watchAir()
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }

    /// Runs while the application is on screen; it reads only the alarms, and only when notices were asked for.
    func watchNotices() async {
        while !Task.isCancelled {
            if notify {
                station.use(access)
                await station.watchAlarms()
                for alarm in newAlarms.take(read: station.alarmsRead, alarms: station.alarms) {
                    showAlarmNotice(alarm, title: strings["notice_title"])
                }
            }
            try? await Task.sleep(nanoseconds: 10_000_000_000)
        }
    }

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
