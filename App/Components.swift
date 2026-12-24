// =============================================================================
// SYNWAVE - Components.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The colours of the theme and the pieces every screen is made of.

import SwiftUI
import SynwaveCore

extension Color {
    init(rgb: UInt32) {
        self.init(
            .sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255, opacity: 1)
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = resolveTheme(defaultTheme, systemDark: true)
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// The main action of a screen: filled with the accent of the theme.
struct FilledButton: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .foregroundColor(Color(rgb: theme.onAccent))
            .background(Capsule().fill(Color(rgb: theme.accent)))
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
    }
}

/// Any other action: an outline, with the words in the colour of the text.
struct OutlineButton: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .foregroundColor(Color(rgb: theme.strong))
            .overlay(Capsule().stroke(Color(rgb: theme.line)))
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
    }
}

/// A full width line of text.
struct Para: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A warning or a refusal: in the alarm colour, and said in words.
struct Warning: View {
    @Environment(\.theme) private var theme
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Para(text).foregroundColor(Color(rgb: theme.alarm))
    }
}

struct Heading: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Para(text).font(.headline).accessibilityAddTraits(.isHeader)
        }
    }
}

struct Field: View {
    @Environment(\.theme) private var theme
    let label: String
    @Binding var value: String
    var limit = 256
    var keyboard: UIKeyboardType = .asciiCapable

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundColor(Color(rgb: theme.muted))
            TextField("", text: $value)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(keyboard)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).stroke(Color(rgb: theme.line)))
                .accessibilityLabel(label)
        }
        .onChange(of: value) { typed in
            if typed.count > limit { value = String(typed.prefix(limit)) }
        }
    }
}

/// A field that hides what is typed, with an eye to show it and hide it again.
struct SecretField: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.theme) private var theme
    let label: String
    @Binding var value: String
    var hint: String?
    var limit = 256
    @State private var visible = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundColor(Color(rgb: theme.muted))
            HStack {
                Group {
                    if visible { TextField("", text: $value) } else { SecureField("", text: $value) }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel(label)
                Button { visible.toggle() } label: { Image(systemName: visible ? "eye.slash" : "eye") }
                    .accessibilityLabel(model.strings[visible ? "hide_secret" : "show_secret"])
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).stroke(Color(rgb: theme.line)))
            if let hint { Para(hint).font(.caption).foregroundColor(Color(rgb: theme.muted)) }
        }
        .onChange(of: value) { typed in
            if typed.count > limit { value = String(typed.prefix(limit)) }
        }
    }
}

/// A box to tick, told with a mark and not only with a colour.
struct Tick: View {
    let label: String
    let checked: Bool
    let change: (Bool) -> Void

    var body: some View {
        Button { change(!checked) } label: {
            HStack(spacing: 12) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                Text(label)
                Spacer()
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(checked ? .isSelected : [])
    }
}

/// A question that has to be answered before something is done.
struct Question: Identifiable {
    let id = UUID()
    let text: String
    let yes: () -> Void
    var no: () -> Void = {}
}

extension View {
    /// Shows the question while there is one. Nothing is done unless the person taps Confirm.
    func asking(_ question: Binding<Question?>, _ strings: Strings) -> some View {
        modifier(Asking(question: question, strings: strings))
    }
}

private struct StopTopicKey: EnvironmentKey {
    static let defaultValue: StationTopic? = nil
}

extension EnvironmentValues {
    /// The station page on the screen, for the stop button of a question; nil outside the pages of the station.
    var stopTopic: StationTopic? {
        get { self[StopTopicKey.self] }
        set { self[StopTopicKey.self] = newValue }
    }
}

/// An alert covers the screen, so it carries the stop button too, when the screen has one. Stopping closes the alert as
/// cancelled.
private struct Asking: ViewModifier {
    @EnvironmentObject private var station: StationController
    @Environment(\.stopTopic) private var topic
    @Binding var question: Question?
    let strings: Strings

    func body(content: Content) -> some View {
        content.alert(
            question?.text ?? "",
            isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }),
            presenting: question
        ) { asked in
            if station.stopShown(on: topic) {
                Button(strings["air_stop"], role: .destructive) { Task { await station.stopInsteadOf(asked.no) } }
                    .disabled(!station.mayStop)
            }
            Button(strings["confirm"]) { asked.yes() }
            Button(strings["cancel"], role: .cancel) { asked.no() }
        }
    }
}
