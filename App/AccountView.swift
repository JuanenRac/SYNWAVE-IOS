// =============================================================================
// SYNWAVE - AccountView.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// Sign in and out, help and about.

import SwiftUI
import SynwaveCore

struct AccountPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var account: AccountController
    @State private var chosen = 0

    var body: some View {
        let strings = model.strings
        let targets = model.places.map(\.target)
        if let session = account.session {
            Para(strings("signed_in_as", session.name, strings[roleKey(session.role)]))
            Para(session.target.base)
            Para(strings[session.twoFactor ? "two_factor_on" : "two_factor_off"])
            if let left = session.recoveryLeft { Para(strings("recovery_codes_left", String(left))) }
            Button(strings["sign_out"]) { Task { await account.signOut() } }.buttonStyle(FilledButton())
        } else if targets.isEmpty {
            Para(strings["sign_in_needs_server"])
        } else {
            let target = targets[min(chosen, targets.count - 1)]
            if targets.count > 1 {
                Button(strings["sign_in_other_path"]) { chosen = (chosen + 1) % targets.count }.buttonStyle(OutlineButton())
            }
            SignInForm(target: target).id(target)
        }
    }
}

private struct SignInForm: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var account: AccountController
    let target: Target
    @State private var loaded = false
    @State private var user = ""
    @State private var password = ""
    @State private var code = ""
    @State private var keep = false

    var body: some View {
        let strings = model.strings
        let name = user.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(spacing: 12) {
            Para(target.base)
            Field(label: strings["user_name"], value: $user, limit: 64)
            SecretField(label: strings["password"], value: $password)
            Field(label: strings["one_time_code"], value: $code, limit: 64)
            Tick(label: strings["remember_me"], checked: keep) { on in
                keep = on
                if !on { account.forget(target) }
            }
            if keep { Para(strings["remember_note"]).font(.caption) }
            Button(strings["sign_in"]) {
                let oneTime = code.trimmingCharacters(in: .whitespacesAndNewlines)
                code = ""
                Task { await account.signIn(target, user: name, password: password, code: oneTime, remember: keep) }
            }
            .buttonStyle(FilledButton())
            .disabled(account.busy || name.isEmpty || password.isEmpty)
        }
        .onAppear {
            if loaded { return }
            loaded = true
            if let kept = account.remembered(target) {
                user = kept.username
                password = kept.password
                keep = true
            }
        }
    }
}

struct HelpPage: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ForEach(["help_connect", "help_sign_in", "help_roles", "help_updates", "help_backup", "help_station", "help_rf"], id: \.self) { key in Para(model.strings[key]) }
    }
}

struct AboutPage: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let strings = model.strings
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        Text("SYNWAVE").font(.title3.weight(.bold))
        Text(strings("about_version", version))
        Text("JuanenRac (Electro Hobby 3D)")
        Text("GPL-3.0-or-later")
        Para(strings["about_text"])
    }
}
