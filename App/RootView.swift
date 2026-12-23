// =============================================================================
// SYNWAVE - RootView.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================

import SwiftUI
import SynwaveCore

enum Page: Hashable { case account, updates, backup, help, about, station(StationTopic) }

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var account: AccountController
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var system
    @State private var pages: [Page] = []

    private var theme: Theme { resolveTheme(model.themeSetting, systemDark: system == .dark) }

    var body: some View {
        NavigationStack(path: $pages) {
            ConnectionView(open: { pages.append($0) })
                .page(theme)
                .navigationDestination(for: Page.self) { page in
                    SubPage(page: page).page(theme)
                }
        }
        .environment(\.theme, theme)
        .tint(Color(rgb: theme.accent))
        .preferredColorScheme(model.themeSetting == themeAuto ? nil : theme.light ? .light : .dark)
        .task { await model.tick() }
        .task(id: phase == .active) {
            if phase == .active { await model.watchLink() }
        }
        .task(id: phase == .active) {
            if phase == .active { await model.watchNotices() }
        }
    }
}

private extension View {
    /// A scrolling page over the background of the theme.
    func page(_ theme: Theme) -> some View {
        ScrollView {
            VStack(spacing: 12) { self }
                .padding(16)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
        }
        .foregroundColor(Color(rgb: theme.text))
        .background(Color(rgb: theme.bg).ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The language key of the title of a station page.
func stationKey(_ topic: StationTopic) -> String {
    switch topic {
    case .station: return "page_status"
    case .programme: return "page_programme"
    case .alarms: return "page_alarms"
    case .settings: return "page_settings"
    case .system: return "page_system"
    }
}

/// Every page but the first one.
struct SubPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var account: AccountController
    @Environment(\.theme) private var theme
    let page: Page

    private var title: String {
        switch page {
        case .account: return model.strings["account"]
        case .updates: return model.strings["updates"]
        case .backup: return model.strings["backup"]
        case .station(let topic): return model.strings[stationKey(topic)]
        case .help: return model.strings["help"]
        case .about: return model.strings["about"]
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            Text(title).font(.title2.weight(.bold)).foregroundColor(Color(rgb: theme.accent)).accessibilityAddTraits(.isHeader)
            if let notice = account.notice { Para(model.strings(notice.rawValue, account.detail)) }
            if account.busy { Para(model.strings["working"]) }
            switch page {
            case .account: AccountPage()
            case .updates: UpdatesPage()
            case .backup: BackupPage()
            case .station(let topic): StationPage(topic: topic)
            case .help: HelpPage()
            case .about: AboutPage()
            }
        }
        .onDisappear { account.clearNotice() }
    }
}
