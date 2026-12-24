// =============================================================================
// SYNWAVE - StationViews.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// Status, programme, alarms, settings and system; the broadcast page is in AirViews.swift. Every state is told in words, and every order that the Android
// application asks to confirm is asked here too.

import SwiftUI
import SynwaveCore

private let codeKeys: [String: [String: String]] = [
    "health": [
        "UNKNOWN": "state_unknown", "STARTING": "health_starting", "ONLINE": "health_online", "DEGRADED": "health_degraded",
        "WARNING": "sev_warning", "ERROR": "sev_error", "CRITICAL": "sev_critical", "MAINTENANCE": "health_maintenance",
        "OFFLINE": "health_offline",
    ],
    "tx": [
        "STOPPED": "tx_stopped", "VALIDATING": "tx_validating", "PREPARING": "tx_preparing", "READY_MUTED": "tx_ready_muted",
        "TX_ACTIVE": "tx_active", "STOPPING": "tx_stopping", "FAULT_MUTED": "rf_fault_muted", "RECOVERY_REQUIRED": "tx_recovery",
    ],
    "cst": Dictionary(uniqueKeysWithValues: [
        "BOOT_SAFE", "DISCOVERY", "SELF_TEST", "DISARMED_READY", "CONFIG_STAGING", "CONFIG_VALIDATING", "CONFIG_PREPARING",
        "CONFIG_COMMITTING", "ARM_PENDING", "ARMED_MUTED", "TX_ACTIVE", "FAULT_LATCHED", "RECOVERY_CHECK",
    ].map { ($0, "cst_" + $0.lowercased()) }),
    "rf": ["MUTED": "rf_muted", "ACTIVE": "rf_active", "FAULT-MUTED": "rf_fault_muted", "UNKNOWN": "state_unknown"],
    "sev": ["INFO": "sev_info", "WARNING": "sev_warning", "ERROR": "sev_error", "CRITICAL": "sev_critical"],
    "quality": [
        "VALID": "q_valid", "STALE": "q_stale", "INVALID": "q_invalid", "UNAVAILABLE": "q_unavailable",
        "SENSOR_FAULT": "q_sensor_fault", "OUT_OF_RANGE": "q_out_of_range", "SATURATED": "q_saturated",
    ],
    "lock": ["OFF": "lock_off", "SET": "lock_set", "UNREADABLE": "lock_unreadable"],
    "cfg": [
        "CREATED": "cfg_created", "STAGED": "cfg_staged", "VALIDATED": "cfg_validated", "PREPARED": "cfg_prepared",
        "COMMITTED": "cfg_committed", "COMPLETE": "cfg_complete", "REJECTED": "cfg_rejected", "ABORTED": "cfg_aborted",
        "EXPIRED": "cfg_expired", "ROLLBACK_REQUIRED": "cfg_rollback",
    ],
    "step": ["stage": "step_stage", "validate": "step_validate", "prepare": "step_prepare", "commit": "step_commit", "abort": "step_abort"],
    "field": [
        "service_label": "field_service_label", "short_label": "field_short_label", "radiotext": "field_radiotext",
        "dls": "field_dls", "audio_source": "field_audio_source", "announcements": "field_announcements",
    ],
    "an": [
        "road_traffic": "an_road_traffic", "transport": "an_transport", "warning": "sev_warning", "news": "an_news",
        "weather": "an_weather", "event": "an_event", "special_event": "an_special_event",
        "programme_information": "an_programme_information", "sport": "an_sport", "financial": "an_financial",
    ],
    "type": ["NUMBER": "type_number", "TEXT": "type_text", "BOOLEAN": "type_boolean"],
    "cond": Dictionary(uniqueKeysWithValues: txConditions.map { ($0, "cond_" + $0.lowercased()) }),
]

/// A code of the server in words; one this version does not know is shown as it is.
private func said(_ strings: Strings, _ group: String, _ code: String) -> String {
    codeKeys[group]?[code].map { strings[$0] } ?? code
}

func canonicalWords(_ strings: Strings, _ code: String) -> String { said(strings, "cst", code) }
func rfWords(_ strings: Strings, _ code: String) -> String { said(strings, "rf", code) }
func conditionWords(_ strings: Strings, _ code: String) -> String { said(strings, "cond", code) }

private func line(_ strings: Strings, _ key: String, _ value: String) -> Para { Para(strings[key] + ": " + value) }

private func summary(_ strings: Strings, _ fields: Fields) -> String {
    var parts = textLimits.compactMap { limit in fields.texts[limit.name].map { said(strings, "field", limit.name) + ": " + $0 } }
    parts += fields.announcements.map { said(strings, "an", $0) }
    return parts.isEmpty ? "—" : parts.joined(separator: " · ")
}

private func dayName(_ strings: Strings, _ day: Int) -> String { strings["day_\(min(max(day, 1), 7))"] }

/// Reads again while the page is on the screen.
struct StationPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var station: StationController
    @Environment(\.scenePhase) private var phase
    let topic: StationTopic

    var body: some View {
        let strings = model.strings
        // Read here, so that a reading that gets old is shown as old also when nothing arrives.
        let fresh = model.now >= 0 && station.fresh()
        VStack(spacing: 10) {
            if model.access == nil {
                Para(strings["notice_expired"])
            } else {
                if let notice = station.notice { Warning(strings(notice.rawValue, station.detail)) }
                if station.busy { Para(strings["working"]) }
                // An auditor gets no status, so none is called old.
                if !fresh && !station.auditOnly { Warning(strings["data_old"]) }
                // The stations are real audio in software: the word about the simulated transmitter does not belong on their page.
                if station.station?.simulated == true && topic != .stations { Para(strings["simulated_data"]) }
                switch topic {
                case .station: StatusBody(fresh: fresh)
                case .broadcast: BroadcastBody(fresh: fresh)
                case .programme: ProgrammeBody(fresh: fresh)
                case .alarms: AlarmsBody(fresh: fresh)
                case .settings: SettingsBody(fresh: fresh)
                case .system: SystemBody(fresh: fresh)
                case .stations: StationsBody()
                }
            }
        }
        .task(id: phase == .active) {
            guard phase == .active else { return }
            await model.watch(topic)
        }
        .onDisappear { station.clearNotice() }
    }
}

private struct StatusBody: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var station: StationController
    @Environment(\.theme) private var theme
    @State private var question: Question?
    let fresh: Bool

    var body: some View {
        let strings = model.strings
        VStack(spacing: 10) {
            if let state = station.station {
                line(strings, "health", said(strings, "health", fresh ? state.health : "UNKNOWN"))
                // The canonical state is the one to show; an older server only has the other.
                let words = state.canonical.isEmpty ? said(strings, "tx", state.state) : said(strings, "cst", state.canonical)
                line(strings, "tx_state", fresh ? words : "—")
                line(strings, "rf_condition", said(strings, "rf", fresh ? state.rfCondition : "UNKNOWN"))
                line(strings, "mute_request_title", strings[muteKey(fresh ? state.mute : .unknown)])
                if fresh {
                    if let reference = state.reference { line(strings, "reference", reference) }
                    if let lock = state.localOnly { line(strings, "local_only", said(strings, "lock", lock)) }
                    if !state.blockers.isEmpty {
                        line(strings, "blockers", state.blockers.map { said(strings, "cond", $0) }.joined(separator: ", "))
                    }
                }
                if fresh && state.referenceLost && station.may(Permission.arm) {
                    Button(strings["holdover_renew"]) {
                        question = Question(text: strings["holdover_renew_confirm"], yes: { Task { await station.renewHoldover() } })
                    }
                    .buttonStyle(OutlineButton())
                    .disabled(station.busy)
                }
                if station.may(Permission.inhibit) {
                    Button(strings["ask_mute"]) {
                        question = Question(text: strings["ask_mute_confirm"], yes: { Task { await station.requestMute() } })
                    }
                    .buttonStyle(FilledButton())
                }
                Heading(strings["telemetry"])
                ForEach(Array(station.readings.enumerated()), id: \.offset) { _, reading in
                    let quality = !fresh && reading.quality == "VALID" ? "STALE" : reading.quality
                    let value = reading.value.map { "\($0) \(reading.unit)" } ?? "—"
                    Para("\(reading.metric): \(value) (\(said(strings, "quality", quality)))")
                }
                Heading(strings["active_alarms"])
                let active = station.alarms.filter(\.active)
                if active.isEmpty { Para(strings["no_alarms"]) }
                ForEach(active) { alarm in Para("\(said(strings, "sev", alarm.severity)): \(alarm.code)") }
            }
        }
        .asking($question, strings)
    }
}

private struct FieldLines: View {
    @EnvironmentObject private var model: AppModel
    let fields: Fields
    let names: [String]

    var body: some View {
        let strings = model.strings
        ForEach(names, id: \.self) { name in
            let value = name == "announcements"
                ? fields.announcements.map { said(strings, "an", $0) }.joined(separator: ", ")
                : fields.texts[name] ?? ""
            Para(said(strings, "field", name) + ": " + (value.isEmpty ? "—" : value))
        }
    }
}

private struct FieldEditor: View {
    @EnvironmentObject private var model: AppModel
    @Binding var fields: Fields

    var body: some View {
        let strings = model.strings
        VStack(spacing: 8) {
            ForEach(textLimits, id: \.name) { item in
                Field(
                    label: said(strings, "field", item.name),
                    value: Binding(
                        get: { fields.texts[item.name] ?? "" },
                        set: { typed in
                            let value = String(typed.prefix(item.limit))
                            fields.texts[item.name] = value.isEmpty ? nil : value
                        }),
                    limit: item.limit, keyboard: .default)
            }
            Para(strings["field_announcements"])
            ForEach(announcementKinds, id: \.self) { kind in
                Tick(label: said(strings, "an", kind), checked: fields.announcements.contains(kind)) { on in
                    if on { fields.announcements.append(kind) } else { fields.announcements.removeAll { $0 == kind } }
                }
            }
        }
    }
}

private struct Editing {
    let table: Timetable
    var entry: Entry
}

private struct ProgrammeBody: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var station: StationController
    @State private var draft: Fields?
    @State private var minutes = ""
    /// The entry being edited and the timetable it was read from.
    @State private var editing: Editing?
    @State private var question: Question?
    let fresh: Bool

    private var free: Bool { fresh && !station.busy }

    var body: some View {
        VStack(spacing: 10) {
            if let programme = station.programme {
                if editing != nil {
                    editor
                } else {
                    inForce(programme)
                    manual(programme)
                    timetable
                }
            }
        }
        .asking($question, model.strings)
    }

    @ViewBuilder private var editor: some View {
        if let current = editing {
            let entry = Binding(get: { editing?.entry ?? current.entry }, set: { editing?.entry = $0 })
            EntryEditor(
                entry: entry, free: free,
                save: {
                    let made = entry.wrappedValue
                    editing = nil
                    Task { await station.save(current.table, made) }
                },
                cancel: { editing = nil })
        }
    }

    @ViewBuilder private func inForce(_ programme: Programme) -> some View {
        let strings = model.strings
        Para(strings["programme_not_linked"])
        line(strings, "local_time", programme.localNow + " (" + programme.zone + ")")
        Heading(strings["section_audio"])
        FieldLines(fields: programme.inForce, names: audioFields)
        Heading(strings["section_dab"])
        FieldLines(fields: programme.inForce, names: dabFields)
        Heading(strings["section_rds"])
        FieldLines(fields: programme.inForce, names: rdsFields)
        Heading(strings["next_change"])
        Para(programme.nextAt.map { $0 + " — " + summary(strings, programme.next) } ?? strings["nothing_scheduled"])
    }

    @ViewBuilder private func manual(_ programme: Programme) -> some View {
        let strings = model.strings
        if let active = programme.override {
            Heading(strings["override_title"])
            Para(strings("override_active", active.actor, active.until ?? strings["until_released"]))
            if station.may(Permission.programme) {
                Button(strings["release"]) { Task { await station.release() } }.buttonStyle(OutlineButton()).disabled(!free)
            }
        }
        if station.may(Permission.programme) {
            if let fields = draft {
                Heading(strings["override_title"])
                FieldEditor(fields: Binding(get: { draft ?? fields }, set: { draft = $0 }))
                Field(label: strings["minutes"], value: Binding(get: { minutes }, set: { minutes = $0.filter(\.isWholeNumber) }),
                      limit: 5, keyboard: .numberPad)
                let wrong = !minutes.isEmpty && !(1...10_080).contains(Int(minutes) ?? 0)
                HStack {
                    Button(strings["apply"]) {
                        let chosen = draft ?? fields
                        let time = Int(minutes)
                        draft = nil
                        Task { await station.override(chosen, minutes: time) }
                    }
                    .buttonStyle(FilledButton())
                    .disabled(!free || fields.isEmpty || wrong)
                    Button(strings["cancel"]) { draft = nil }.buttonStyle(OutlineButton())
                }
            } else {
                Button(strings["override_title"]) { draft = Fields() }.buttonStyle(OutlineButton())
            }
        }
    }

    @ViewBuilder private var timetable: some View {
        let strings = model.strings
        Heading(strings["preview_week"])
        if station.preview.isEmpty { Para(strings["nothing_scheduled"]) }
        ForEach(Array(station.preview.prefix(40).enumerated()), id: \.offset) { _, change in
            Para(change.local + " — " + summary(strings, change.fields))
        }
        if let table = station.timetable {
            let mayEdit = station.may(Permission.configure)
            if mayEdit {
                Button(strings["defaults"]) { editing = Editing(table: table, entry: table.defaults) }.buttonStyle(OutlineButton())
            }
            ForEach([weekly, oneOffEvents], id: \.self) { kind in
                Heading(strings[kind == weekly ? "weekly_grid" : "one_off_events"])
                let entries = table.entries(kind)
                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                    row(table, entry, mayEdit)
                }
                if mayEdit && entries.count < entriesMax {
                    Button(strings["add"]) {
                        editing = Editing(table: table, entry: Entry(
                            kind: kind, id: String(kind.prefix(1)) + "-" + String(newIdentifier().prefix(12)),
                            days: kind == weekly ? [1, 2, 3, 4, 5] : []))
                    }
                    .buttonStyle(OutlineButton())
                }
            }
        }
    }

    @ViewBuilder private func row(_ table: Timetable, _ entry: Entry, _ mayEdit: Bool) -> some View {
        let strings = model.strings
        let days = entry.kind == weekly ? entry.days.map { dayName(strings, $0) }.joined(separator: " ") + " " : ""
        Para(entry.name + " · " + days + entry.start + " – " + entry.end + " · " + summary(strings, entry.fields))
        if mayEdit {
            HStack {
                Button(strings["edit"]) { editing = Editing(table: table, entry: entry) }
                Button(strings["remove"]) {
                    question = Question(
                        text: strings("remove_confirm", entry.name),
                        yes: { Task { await station.save(table, entry, remove: true) } })
                }
                .disabled(!free)
            }
            .buttonStyle(OutlineButton())
        }
    }
}

private struct EntryEditor: View {
    @EnvironmentObject private var model: AppModel
    @Binding var entry: Entry
    let free: Bool
    let save: () -> Void
    let cancel: () -> Void

    var body: some View {
        let strings = model.strings
        VStack(spacing: 8) {
            if entry.kind == defaultsKind {
                Heading(strings["defaults"])
                Field(label: strings["time_zone"], value: $entry.zone, limit: 64)
            } else {
                Field(label: strings["entry_name"], value: $entry.name, limit: 64, keyboard: .default)
                if entry.kind == weekly {
                    ForEach(1...7, id: \.self) { day in
                        Tick(label: dayName(strings, day), checked: entry.days.contains(day)) { on in
                            if on { entry.days.append(day) } else { entry.days.removeAll { $0 == day } }
                        }
                    }
                }
                let hint = entry.kind == weekly ? "HH:MM" : "YYYY-MM-DDTHH:MM"
                Field(label: strings["start_time"] + " (" + hint + ")", value: $entry.start, limit: 16, keyboard: .numbersAndPunctuation)
                Field(label: strings["end_time"] + " (" + hint + ")", value: $entry.end, limit: 16, keyboard: .numbersAndPunctuation)
            }
            FieldEditor(fields: $entry.fields)
            HStack {
                Button(strings["save"], action: save).buttonStyle(FilledButton()).disabled(!free || !isComplete(entry))
                Button(strings["cancel"], action: cancel).buttonStyle(OutlineButton())
            }
        }
    }
}

private struct AlarmsBody: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var station: StationController
    @State private var question: Question?
    let fresh: Bool

    var body: some View {
        let strings = model.strings
        let free = fresh && !station.busy
        VStack(spacing: 10) {
            NoticeSwitch()
            ForEach([true, false], id: \.self) { active in
                Heading(strings[active ? "active_alarms" : "closed_alarms"])
                let list = station.alarms.filter { $0.active == active }
                if list.isEmpty { Para(strings["no_alarms"]) }
                ForEach(list) { alarm in
                    VStack(spacing: 4) {
                        Para("\(said(strings, "sev", alarm.severity)): \(alarm.code)")
                        Para(strings("since", alarm.startedAt))
                        if !alarm.active && !alarm.updatedAt.isEmpty { Para(strings("closed_at", alarm.updatedAt)) }
                        if alarm.latched { Para(strings["latched"]) }
                        if let by = alarm.acknowledgedBy { Para(strings("acknowledged_by", by)) }
                        HStack {
                            if alarm.acknowledgedBy == nil && station.may(Permission.acknowledge) {
                                Button(strings["acknowledge"]) {
                                    question = Question(
                                        text: strings("acknowledge_confirm", alarm.code),
                                        yes: { Task { await station.acknowledge(alarm) } })
                                }
                                .disabled(!free)
                            }
                            if alarm.active && alarm.latched && station.may(Permission.clearFault) {
                                Button(strings["clear_fault"]) {
                                    question = Question(
                                        text: strings("clear_fault_confirm", alarm.code),
                                        yes: { Task { await station.clearFault(alarm) } })
                                }
                                .disabled(!free)
                            }
                        }
                        .buttonStyle(OutlineButton())
                    }
                }
            }
            Heading(strings["recent_events"])
            ForEach(station.events) { event in Para("\(event.time) \(said(strings, "sev", event.severity)) \(event.type)") }
        }
        .asking($question, strings)
    }
}

private struct SettingsBody: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var station: StationController
    @State private var rows = [SettingRow()]
    @State private var invalid = false
    @State private var question: Question?
    let fresh: Bool

    var body: some View {
        let strings = model.strings
        VStack(spacing: 10) {
            if let settings = station.settings {
                line(strings, "generation", station.station.map { String($0.generation) } ?? "—")
                Heading(strings["current_settings"])
                if settings.isEmpty { Para(strings["no_settings"]) }
                ForEach(settings) { item in Para("\(item.name): \(item.value)") }
                if !station.may(Permission.configure) {
                    Para(strings["no_configure"])
                } else {
                    Heading(strings["new_change"])
                    Para(strings["change_note"])
                    if let open = station.transaction { transaction(open) } else { editor }
                }
            }
        }
        .asking($question, strings)
    }

    @ViewBuilder private var editor: some View {
        let strings = model.strings
        ForEach($rows) { $row in
            Field(label: strings["setting_name"], value: $row.name, limit: 64)
            Button(strings["setting_type"] + ": " + said(strings, "type", row.type.rawValue)) {
                let all = SettingType.allCases
                row.type = all[((all.firstIndex(of: row.type) ?? 0) + 1) % all.count]
            }
            .buttonStyle(OutlineButton())
            Field(label: strings["setting_value"], value: $row.value)
            if rows.count > 1 {
                Button(strings["remove"]) { rows.removeAll { $0.id == row.id } }.buttonStyle(OutlineButton())
            }
        }
        if invalid { Warning(strings["invalid_settings"]) }
        if rows.count < settingsMax { Button(strings["add"]) { rows.append(SettingRow()) }.buttonStyle(OutlineButton()) }
        Button(strings["create_change"]) {
            let sent = rows
            Task { invalid = !(await station.create(sent)) }
        }
        .buttonStyle(FilledButton())
        .disabled(!fresh || station.busy)
    }

    @ViewBuilder private func transaction(_ open: ConfigTransaction) -> some View {
        let strings = model.strings
        Para("\(open.id): \(said(strings, "cfg", open.state)) (\(open.baseGeneration) → \(open.targetGeneration))")
        ForEach(Array(open.report.enumerated()), id: \.offset) { _, item in Para("\(item.rule): \(item.result)") }
        ForEach(stepsFor(open.state), id: \.self) { step in
            Button(said(strings, "step", step)) {
                if step == "commit" {
                    question = Question(text: strings["commit_confirm"], yes: { Task { await station.step("commit") } })
                } else {
                    Task { await station.step(step) }
                }
            }
            .buttonStyle(OutlineButton())
            .disabled(!fresh || station.busy)
        }
        if stepsFor(open.state).isEmpty {
            Button(strings["new_change"]) {
                station.nextTransaction()
                rows = [SettingRow()]
            }
            .buttonStyle(OutlineButton())
        }
    }
}

private struct SystemBody: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var station: StationController
    @State private var question: Question?
    let fresh: Bool

    var body: some View {
        let strings = model.strings
        VStack(spacing: 10) {
            if let state = station.station { line(strings, "health", said(strings, "health", fresh ? state.health : "UNKNOWN")) }
            if let me = station.me { Para(strings("signed_in_as", me.actor, strings[roleKey(me.role)])) }
            if station.administrator, let info = station.info { program(info) }
            if station.may(Permission.audit) {
                Heading(strings["audit_log"])
                if station.auditUnchecked { Para(strings["audit_no_check"]) }
                if let check = station.auditCheck {
                    if check.intact {
                        Para(strings["audit_intact"])
                    } else {
                        Warning(strings("audit_broken", check.brokenAt.map { String($0 + 1) } ?? "—"))
                    }
                    Para(strings("audit_counts", String(check.entries), String(check.unsealed)))
                }
                ForEach(Array(station.audit.reversed().enumerated()), id: \.offset) { _, entry in Para(entry).font(.caption) }
            }
        }
        .asking($question, strings)
    }

    @ViewBuilder private func program(_ info: SystemInfo) -> some View {
        let strings = model.strings
        Heading(strings["server_program"])
        Para(strings("about_version", info.version))
        line(strings, "platform", info.platform)
        line(strings, "uptime", "\(info.uptimeSeconds / 86_400) d \(info.uptimeSeconds / 3600 % 24) h \(info.uptimeSeconds / 60 % 60) min")
        line(strings, "free_memory", "\(info.freeMemory >> 20) / \(info.totalMemory >> 20) MiB")
        if let disk = info.freeDisk { line(strings, "free_disk", "\(disk >> 20) MiB") }
        if let mqtt = info.mqttConnected { line(strings, "mqtt", strings[mqtt ? "connected" : "not_connected"]) }
        line(strings, "active_alarms", "\(info.activeAlarms) (\(said(strings, "sev", "CRITICAL")): \(info.criticalAlarms))")
        if info.restartAvailable {
            Button(strings["restart_server"]) {
                question = Question(text: strings["restart_confirm"], yes: { Task { await station.restart() } })
            }
            .buttonStyle(OutlineButton())
            .disabled(!fresh || station.busy)
        }
        Heading(strings["server_log"])
        ForEach(Array(station.log.reversed().enumerated()), id: \.offset) { _, entry in Para(entry).font(.caption) }
    }
}
