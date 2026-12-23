// =============================================================================
// SYNWAVE - SynwaveApp.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================

import SwiftUI
import UserNotifications

@main
struct SynwaveApp: App {
    @StateObject private var model = AppModel()

    init() {
        UNUserNotificationCenter.current().delegate = NoticePresenter.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.account)
                .environmentObject(model.station)
        }
    }
}
