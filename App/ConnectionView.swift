// =============================================================================
// SYNWAVE - ConnectionView.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The first screen: the state of the link, the server, the menu and the theme.

import SwiftUI
import SynwaveCore

private func stateKey(_ connection: Connection) -> String {
    switch connection {
    case .notConfigured: return "not_configured"
    case .connecting: return "connecting"
    case .connected: return "connected"
    case .stale: return "stale"
    case .notConnected: return "not_connected"
    }
}

private func failureKey(_ failure: Failure) -> String {
    switch failure {
    case .unreachable: return "failure_unreachable"
    case .certificate: return "failure_certificate"
    case .notSynwave: return "failure_not_synwave"
    case .noWifi: return "failure_no_wifi"
    }
}

func muteKey(_ mute: Mute) -> String {
    switch mute {
    case .requested: return "mute_requested"
    case .confirmed: return "mute_confirmed"
    case .unconfirmed: return "mute_unconfirmed"
    case .noReport: return "mute_no_report"
    case .noToken: return "mute_no_token"
    case .refused: return "mute_refused"
    case .unknown: return "mute_unknown"
    }
}

private func pathKey(_ path: ServerPath) -> String { path == .ethernet ? "path_ethernet" : "path_screen_wifi" }

private func choiceKey(_ choice: PathChoice) -> String {
    switch choice {
    case .auto: return "path_auto"
    case .ethernet: return "path_ethernet"
    case .screenWifi: return "path_screen_wifi"
    }
}

struct ConnectionView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.theme) private var theme
    let open: (Page) -> Void

    var body: some View {
        let strings = model.strings
        let view = model.view
        VStack(spacing: 12) {
            Text("SYNWAVE").font(.largeTitle.weight(.heavy)).foregroundColor(Color(rgb: theme.accent)).accessibilityAddTraits(.isHeader)
            Text(strings[stateKey(view.connection)]).font(.title3)
            if let failure = view.failure { Para(strings[failureKey(failure)]) }
            if let path = view.path, let age = view.age {
                Para(strings("last_answer", String(Int(age)), strings[pathKey(path)], view.version ?? ""))
            }
            if view.connection != .notConfigured {
                // Not told by colour alone: the words say it, and anything but a confirmation is also heavier.
                Para(strings("mute_state", strings[muteKey(view.mute)]))
                    .foregroundColor(Color(rgb: view.mute == .confirmed ? theme.text : theme.alarm))
                    .font(.body.weight(view.mute == .confirmed ? .regular : .bold))
            }
            ServerForm().id("\(model.book.active)/\(model.book.profiles.count)")
            ProfileRow()
            MainMenu(open: open)
            ThemePicker()
        }
    }
}

private struct ServerForm: View {
    @EnvironmentObject private var model: AppModel
    @State private var loaded = false
    @State private var ethernet = ""
    @State private var screenWifi = ""
    @State private var fingerprint = ""
    @State private var choice = PathChoice.auto
    @State private var name = ""
    @State private var token = ""

    var body: some View {
        let strings = model.strings
        let ethernetWrong = !blank(ethernet) && parseAddress(ethernet) == nil
        let screenWrong = !blank(screenWifi) && parseAddress(screenWifi) == nil
        let fingerprintWrong = !blank(fingerprint) && parseFingerprint(fingerprint) == nil
        let tokenWrong = !blank(token) && !isToken(trimmed(token))
        VStack(spacing: 12) {
            Field(label: strings["ethernet_address"], value: $ethernet, keyboard: .URL)
            if ethernetWrong { Warning(strings["address_wrong"]) }
            Field(label: strings["screen_wifi_address"], value: $screenWifi, keyboard: .URL)
            if screenWrong { Warning(strings["address_wrong"]) }
            Field(label: strings["fingerprint"], value: $fingerprint)
            if fingerprintWrong { Warning(strings["fingerprint_wrong"]) }
            if parseAddress(screenWifi) != nil && blank(fingerprint) { Para(strings["fingerprint_needed"]) }
            SecretField(label: strings["token"], value: $token, hint: strings[tokenWrong ? "token_wrong" : "token_hint"], limit: 512)
            ForEach(PathChoice.allCases, id: \.self) { option in
                Button { choice = option } label: {
                    HStack(spacing: 12) {
                        Image(systemName: choice == option ? "largecircle.fill.circle" : "circle")
                        Text(strings[choiceKey(option)])
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(choice == option ? .isSelected : [])
            }
            Field(label: strings["profile_name"], value: $name, limit: profileNameMax, keyboard: .default)
            Button(strings["save"]) {
                model.token = trimmed(token)
                let settings = ServerSettings(
                    ethernetAddress: trimmed(ethernet), screenWifiAddress: trimmed(screenWifi),
                    fingerprint: trimmed(fingerprint), choice: choice)
                model.save(model.book.update(profileOf(name, settings)))
            }
            .buttonStyle(FilledButton())
            .disabled(ethernetWrong || screenWrong || fingerprintWrong || tokenWrong)
        }
        .onAppear(perform: load)
    }

    private func load() {
        // Only once: coming back from another page keeps what was being typed.
        if loaded { return }
        loaded = true
        let saved = model.settings
        ethernet = saved.ethernetAddress
        screenWifi = saved.screenWifiAddress
        fingerprint = saved.fingerprint
        choice = saved.choice
        name = model.book.current.name
        token = model.token
    }

    private func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func blank(_ text: String) -> Bool { trimmed(text).isEmpty }
}

/// The saved servers: choose one, add one or delete the one in use.
private struct ProfileRow: View {
    @EnvironmentObject private var model: AppModel
    @State private var question: Question?

    private func label(_ index: Int) -> String {
        let name = model.book.profiles[index].name
        return name.isEmpty ? "\(model.strings["profile_unnamed"]) \(index + 1)" : name
    }

    var body: some View {
        let strings = model.strings
        VStack(spacing: 8) {
            Menu {
                ForEach(model.book.profiles.indices, id: \.self) { index in
                    Button((index == model.book.active ? "\u{2713} " : "") + label(index)) { model.save(model.book.select(index)) }
                }
            } label: {
                Text(strings["profile"] + ": " + label(model.book.active))
            }
            HStack {
                Button(strings["profile_new"]) { model.save(model.book.add()) }
                    .disabled(model.book.profiles.count >= profilesMax)
                Button(strings["profile_delete"]) {
                    question = Question(text: strings("profile_delete_confirm", label(model.book.active)), yes: { model.save(model.book.remove()) })
                }
            }
            .buttonStyle(OutlineButton())
        }
        .asking($question, strings)
    }
}

private struct MainMenu: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var account: AccountController
    let open: (Page) -> Void

    var body: some View {
        let strings = model.strings
        let session = account.session
        // With a typed token the station can be read; an auditor has only the audit, which is on the system page.
        let topics: [StationTopic] = session?.role == auditorRole ? [.system] : [.station, .broadcast, .stations, .programme, .alarms, .settings, .system]
        VStack(spacing: 8) {
            if let session { Text(strings("signed_in_as", session.name, strings[roleKey(session.role)])) }
            if model.access != nil {
                ForEach(topics, id: \.self) { topic in
                    Button(strings[stationKey(topic)]) { open(.station(topic)) }.buttonStyle(OutlineButton())
                }
            }
            Button(strings[session == nil ? "sign_in" : "account"]) { open(.account) }.buttonStyle(OutlineButton())
            if account.rights.contains(.seeUpdates) {
                Button(strings["updates"]) { open(.updates) }.buttonStyle(OutlineButton())
            }
            if account.rights.contains(.backup) {
                Button(strings["backup"]) { open(.backup) }.buttonStyle(OutlineButton())
            }
            HStack {
                Button(strings["help"]) { open(.help) }
                Button(strings["about"]) { open(.about) }
            }
            .buttonStyle(OutlineButton())
        }
    }
}

private struct ThemePicker: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let strings = model.strings
        let options = [(themeAuto, "theme_auto")] + themes.map { ($0.id, $0.label) }
        let chosen = options.first { $0.0 == model.themeSetting }?.1 ?? "theme_auto"
        Menu {
            ForEach(options, id: \.0) { option in
                // The chosen one carries a mark, not only a colour.
                Button((option.0 == model.themeSetting ? "\u{2713} " : "") + strings[option.1]) { model.choose(theme: option.0) }
            }
        } label: {
            Text(strings["theme"] + ": " + strings[chosen])
        }
    }
}
