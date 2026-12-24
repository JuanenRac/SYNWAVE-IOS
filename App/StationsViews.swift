// =============================================================================
// SYNWAVE - StationsViews.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The DAB+ streaming stations: state, source in use, texts, level meters, alarms and the multiplex, and hearing one of them.
// They are added and changed in SYNWAVE-STUDIO.

import SwiftUI
import SynwaveCore

private let sourceKeys = ["main": "st_main", "backup": "st_backup", "file": "st_file", "silence": "st_silence", "off": "st_off"]
private let alarmKeys = [
    "SILENCE": "sta_silence", "BACKUP": "sta_backup", "FILE": "sta_file", "DEAD_AIR": "sta_dead_air", "ENCODER": "sta_encoder",
    "MUX_INPUT": "sta_mux_input", "CHAIN": "sta_chain",
]
private let severityKeys = ["INFO": "sev_info", "WARNING": "sev_warning", "ERROR": "sev_error", "CRITICAL": "sev_critical"]

/// A framed block of the page with its title in the accent of the theme.
private struct Panel<Content: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Para(title).font(.headline).foregroundColor(Color(rgb: theme.accent)).accessibilityAddTraits(.isHeader)
            content
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(rgb: theme.surface)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(rgb: theme.line)))
    }
}

struct StationsBody: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var station: StationController
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let strings = model.strings
        VStack(spacing: 10) {
            Para(strings["stations_intro"])
            if station.stationsMissing {
                Para(strings["stations_not_offered"])
            } else {
                if station.stationsSilent { Warning(strings["stations_no_answer"]) }
                if let view = station.stations {
                    if let report = view.report, view.enabled {
                        list(report)
                    } else {
                        Para(strings["stations_off"])
                    }
                }
            }
        }
        // Leaving the page, or the application, ends the sound.
        .onDisappear { station.stopListening() }
        .onChange(of: phase) { now in if now == .background { station.stopListening() } }
    }

    @ViewBuilder private func list(_ report: StationsReport) -> some View {
        let strings = model.strings
        // Read here, so that a reading that gets old is shown as old also when nothing arrives.
        let fresh = model.now >= 0 && station.stationsFresh()
        if !fresh && !station.stationsSilent { Warning(strings["data_old"]) }
        if station.listenFailed { Warning(strings["stations_listen_failed"]) }

        // The station being heard has its meters at the top, with the levels the server reports.
        if let one = report.stations.first(where: { $0.id == station.listening }) {
            Panel(title: strings("stations_playing", one.name)) {
                Meters(levels: shownLevels(one, fresh: fresh), at: station.stationsAt ?? 0).id(one.id)
                Button(strings["stations_stop_listen"]) { station.listen(one.id) }.buttonStyle(OutlineButton())
            }
        }

        Heading(strings["stations_ensemble"])
        Para("\(report.ensembleLabel) (\(report.ensembleId))")
        Para(strings["stations_channel"] + ": " + report.channel + " — " + strings["stations_not_air"])
        Para(strings["stations_encoder"] + ": " + report.encoder)
        Para(strings["stations_capacity"] + ": " + (report.capacityUsed ?? "—") + " / " + (report.capacityTotal ?? "—"))
        Para(strings["stations_chain"] + ": " + (report.chainState ?? "—"))
        Para(strings["frames"] + ": " + (report.chainFrames ?? "—"))

        Heading(strings["active_alarms"])
        if report.alarms.isEmpty { Para(strings["no_alarms"]) }
        ForEach(Array(report.alarms.enumerated()), id: \.offset) { _, alarm in
            let name = report.stations.first { $0.id == alarm.station }?.name
            Warning(severity(alarm.severity) + ": " + (name.map { "\($0): " } ?? "") + words(alarmKeys, alarm.code))
        }

        if report.stations.isEmpty { Para(strings["stations_none"]) }
        ForEach(report.stations) { one in card(one, fresh: fresh) }
    }

    @ViewBuilder private func card(_ one: StreamStation, fresh: Bool) -> some View {
        let strings = model.strings
        Panel(title: one.name) {
            Para(strings["stations_source"] + ": " + words(sourceKeys, one.source))
            Meters(levels: shownLevels(one, fresh: fresh), at: station.stationsAt ?? 0)
            Para(strings["stations_stream_title"] + ": " + (one.title.isEmpty ? "—" : one.title))
            Para(strings["stations_dls"] + ": " + (one.dls.isEmpty ? "—" : one.dls))
            ForEach(Array(one.alarms.enumerated()), id: \.offset) { _, alarm in Warning(words(alarmKeys, alarm.code)) }
            Para("\(one.label) · \(one.serviceId) · \(one.bitrateKbps ?? "—") kbit/s").font(.caption)
            let heard = station.listening == one.id
            Button(strings[heard ? "stations_stop_listen" : "stations_listen"]) { station.listen(one.id) }
                .buttonStyle(OutlineButton())
                .disabled(!heard && one.source == "off")
        }
    }

    /// A code of the service in words; one this version does not know is shown as it is.
    private func words(_ keys: [String: String], _ code: String) -> String { keys[code].map { model.strings[$0] } ?? code }

    private func severity(_ code: String) -> String { words(severityKeys, code.uppercased()) }
}
