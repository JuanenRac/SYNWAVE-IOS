// =============================================================================
// SYNWAVE - Notices.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// Phone notices of new alarms. Off until the person asks for them, and only while the application is on screen: nothing
// is kept running in the background.

import SwiftUI
import SynwaveCore
import UserNotifications

/// Lets a notice be shown while the application is open, which is the only time one is made.
final class NoticePresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NoticePresenter()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }
}

func showAlarmNotice(_ alarm: Alarm, title: String) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = "\(alarm.severity) \(alarm.code)"
    content.sound = .default
    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: alarm.id, content: content, trigger: nil))
}

/// Turns the phone notices on or off; the system is asked first.
struct NoticeSwitch: View {
    @EnvironmentObject private var model: AppModel
    @State private var refused = false

    var body: some View {
        let strings = model.strings
        VStack(spacing: 4) {
            Tick(label: strings["notify_alarms"], checked: model.notify) { on in
                refused = false
                guard on else {
                    model.setNotify(false)
                    return
                }
                Task {
                    let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true
                    refused = !granted
                    model.setNotify(granted)
                }
            }
            Para(strings[refused ? "notify_refused" : "notify_hint"]).font(.caption)
        }
    }
}
