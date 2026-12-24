// =============================================================================
// SYNWAVE - AirViews.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The broadcast page and the stop button. Arming and going on air ask first; stopping does not.

import SwiftUI
import SynwaveCore

private func phaseWords(_ strings: Strings, _ phase: Phase, _ detail: String = "") -> String {
    let key: String
    switch phase {
    case .requested: key = "phase_requested"
    case .confirmed: key = "phase_confirmed"
    case .unconfirmed: key = "phase_unconfirmed"
    case .refused: key = "phase_refused"
    }
    return detail.isEmpty ? strings[key] : strings[key] + " (" + detail + ")"
}

private func destinationWords(_ strings: Strings, _ destination: String) -> String {
    switch destination {
    case Destination.load.rawValue: return strings["dest_load"]
    case Destination.antenna.rawValue: return strings["dest_antenna"]
    default: return destination
    }
}

/// Fixed under the page: it does not scroll away, and it does not wait for another order or for a fresh reading.
struct StopBar: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var station: StationController
    @Environment(\.theme) private var theme

    var body: some View {
        let strings = model.strings
        VStack(spacing: 6) {
            if !station.mayStop { Para(strings["air_stop_sign_in"]) }
            Button {
                Task { await station.stopEmission() }
            } label: {
                Text(strings["air_stop"])
                    .font(.title2.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .foregroundColor(Color(rgb: theme.onAlarm))
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(rgb: theme.alarmFill)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!station.mayStop)
            .opacity(station.mayStop ? 1 : 0.4)
            if let stop = station.stopPhase { Para(strings["air_stop_request"] + ": " + phaseWords(strings, stop)) }
        }
        .frame(maxWidth: 700)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color(rgb: theme.bg).ignoresSafeArea(edges: .bottom))
    }
}

struct BroadcastBody: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var station: StationController
    @Environment(\.theme) private var theme
    @State private var destination = Destination.load
    @State private var question: Question?
    /// The arming as it was when the person asked to go on air: that one is confirmed, or none.
    @State private var activating: Arming?
    let fresh: Bool

    private var current: Arming? { fresh ? station.air.arming : nil }

    var body: some View {
        let strings = model.strings
        let air = station.air
        VStack(spacing: 10) {
            if let state = station.station {
                Para(strings["air_note"])
                line(strings["air_state"], fresh && !air.state.isEmpty ? canonicalWords(strings, air.state) : strings["state_unknown"])
                line(strings["rf_condition"], rfWords(strings, fresh ? state.rfCondition : "UNKNOWN"))
                if fresh && !state.blockers.isEmpty {
                    line(strings["blockers"], state.blockers.map { conditionWords(strings, $0) }.joined(separator: ", "))
                }
                if let order = station.lastOrder {
                    // A confirmation is only repeated while the reading behind it is recent.
                    let phase = !fresh && order.phase == .confirmed ? .unconfirmed : order.phase
                    line(strings[order.kind == .arm ? "air_arm_request" : "air_activate_request"], phaseWords(strings, phase, order.detail))
                }
                if station.stopPhase == nil, let stop = air.stop {
                    line(strings["air_stop_request"], phaseWords(strings, fresh ? stop : .unconfirmed))
                }
                if !station.may(Permission.arm) && !station.may(Permission.transmit) {
                    Para(strings["air_no_permission"])
                } else {
                    orders
                }
            }
        }
        .asking($question, strings)
        .onChange(of: current) { now in
            // Gone, replaced or grown old: the question goes with it.
            if let asked = activating, asked.id != now?.id || asked.digest != now?.digest {
                activating = nil
                question = nil
            }
        }
    }

    private func line(_ label: String, _ value: String) -> Para { Para(label + ": " + value) }

    @ViewBuilder private var orders: some View {
        let strings = model.strings
        if !station.armOffered { Para(strings["air_arm_off"]) }
        if station.may(Permission.arm) {
            Heading(strings["air_destination"])
            ForEach(Destination.allCases, id: \.self) { choice in
                Button { destination = choice } label: {
                    HStack(spacing: 12) {
                        Image(systemName: destination == choice ? "largecircle.fill.circle" : "circle")
                        Text(destinationWords(strings, choice.rawValue))
                        Spacer()
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(destination == choice ? .isSelected : [])
            }
            Button(strings["air_arm"]) {
                let chosen = destination
                activating = nil
                question = Question(
                    text: strings("air_arm_confirm", destinationWords(strings, chosen.rawValue)),
                    yes: { Task { await station.requestArm(chosen) } })
            }
            .buttonStyle(FilledButton())
            .disabled(!fresh || !station.canArm())
        }
        if let arming = current {
            let warnings = arming.warnings.isEmpty ? strings["air_no_warnings"] : arming.warnings.joined(separator: ", ")
            Heading(strings["air_summary"])
            line(strings["air_destination"], destinationWords(strings, arming.destination))
            Para(strings("air_warnings", warnings))
            Para(strings("air_expires", arming.expiresAt))
            if station.may(Permission.transmit) {
                Button(strings["air_activate"]) {
                    activating = arming
                    question = Question(
                        text: strings("air_activate_confirm", destinationWords(strings, arming.destination), warnings),
                        yes: {
                            activating = nil
                            Task { await station.requestActivate(arming) }
                        },
                        no: { activating = nil })
                }
                .buttonStyle(FilledButton())
                .disabled(!station.canActivate(arming))
            }
        }
    }
}
