// =============================================================================
// SYNWAVE - StationMeters.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// Level meters as in a studio: a dBFS scale, green, amber and red zones, the RMS level as a bar and the peak held as a mark.

import SwiftUI
import SynwaveCore

private let zones: [(from: Double, to: Double, colour: Color)] = [
    (0, meterFill(meterAmberDb), Color(rgb: 0x22A85A)),
    (meterFill(meterAmberDb), meterFill(meterRedDb), Color(rgb: 0xE0A100)),
    (meterFill(meterRedDb), 1, Color(rgb: 0xE0313F)),
]

/// What the held peak is worked out from.
private struct Sample: Equatable {
    let peak: Double?
    let at: TimeInterval
}

/// One channel: its name and numbers, and the bar under them.
private struct Meter: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.theme) private var theme
    @State private var hold = PeakHold()
    @State private var held: Double?
    let name: String
    let peak: Double?
    let rms: Double?
    /// The time of the reading, so the held peak can fall.
    let at: TimeInterval

    var body: some View {
        let number = { (value: Double?) in value.map { String(format: "%.0f", locale: .current, $0) } ?? "—" }
        let words = peak == nil && rms == nil ? model.strings["stations_no_level"] : model.strings("stations_level", number(peak), number(rms))
        VStack(alignment: .leading, spacing: 3) {
            Para(name + " · " + words).font(.caption)
            // The line above says the same, so the bar is not read out.
            bar.frame(height: 14).clipShape(RoundedRectangle(cornerRadius: 3)).accessibilityHidden(true)
        }
        .onAppear { held = hold.next(peak, at: at) }
        .onChange(of: Sample(peak: peak, at: at)) { sample in held = hold.next(sample.peak, at: sample.at) }
    }

    private var bar: some View {
        GeometryReader { space in
            let width = space.size.width
            ZStack(alignment: .leading) {
                zoneRow(width, opacity: 0.22)
                zoneRow(width, opacity: 1)
                    .mask(alignment: .leading) { Rectangle().frame(width: width * meterFill(rms)) }
                    .animation(.easeOut(duration: 0.4), value: rms)
                if held != nil {
                    Rectangle().fill(Color(rgb: theme.strong)).frame(width: 3)
                        .offset(x: min(max(width * meterFill(held) - 1.5, 0), width - 3))
                        .animation(.easeOut(duration: 0.25), value: held)
                }
            }
        }
    }

    private func zoneRow(_ width: CGFloat, opacity: Double) -> some View {
        HStack(spacing: 0) {
            ForEach(zones.indices, id: \.self) { index in
                Rectangle().fill(zones[index].colour.opacity(opacity)).frame(width: width * (zones[index].to - zones[index].from))
            }
        }
    }
}

/// The dBFS numbers under a pair of meters.
private struct Scale: View {
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { space in
            ForEach(meterMarks, id: \.self) { mark in
                Text(String(mark)).font(.caption2).foregroundColor(Color(rgb: theme.muted))
                    .position(x: min(max(space.size.width * meterFill(Double(mark)), 10), space.size.width - 8), y: 7)
            }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}

/// The two meters of one station, with their scale.
struct Meters: View {
    @EnvironmentObject private var model: AppModel
    let levels: Levels?
    let at: TimeInterval

    var body: some View {
        VStack(spacing: 3) {
            Meter(name: model.strings["stations_left"], peak: levels?.peakLeft, rms: levels?.rmsLeft, at: at)
            Meter(name: model.strings["stations_right"], peak: levels?.peakRight, rms: levels?.rmsRight, at: at)
            Scale()
        }
    }
}
