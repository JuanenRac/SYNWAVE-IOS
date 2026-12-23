// =============================================================================
// SYNWAVE - Themes.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The themes, the same catalogue as SYNWAVE-STUDIO and SYNWAVE-ANDROID (test resource themes.json). The main one is
// the white, silver, red and black of the logo and banner. A theme changes colours only: every state is also told in words.

/// The colours of one theme, as 0xRRGGBB.
public struct Theme: Equatable, Sendable {
    public let id: String
    public let label: String
    public let light: Bool
    public let bg, surface, line, muted, text, strong, accent, onAccent, alarm, alarmFill, onAlarm: UInt32
}

/// The choice that follows the light or dark setting of the system.
public let themeAuto = "auto"
public let defaultTheme = "synwave"

public let themes: [Theme] = [
    Theme(id: "synwave", label: "theme_synwave", light: false,
          bg: 0x0B0B0D, surface: 0x16171A, line: 0x5E656E, muted: 0x9BA1A8, text: 0xD8DDE4, strong: 0xFFFFFF, accent: 0xD90429, onAccent: 0xFFFFFF, alarm: 0xFF2A3C, alarmFill: 0xD90429, onAlarm: 0xFFFFFF),
    Theme(id: "synwave-light", label: "theme_synwave_light", light: true,
          bg: 0xFFFFFF, surface: 0xF1F3F5, line: 0x767D86, muted: 0x565C64, text: 0x2B2E33, strong: 0x0B0B0D, accent: 0xD90429, onAccent: 0xFFFFFF, alarm: 0xB00020, alarmFill: 0xD90429, onAlarm: 0xFFFFFF),
    Theme(id: "silver", label: "theme_silver", light: false,
          bg: 0x17191D, surface: 0x22252A, line: 0x767E88, muted: 0xB4BAC2, text: 0xDDE1E6, strong: 0xFFFFFF, accent: 0xD8DDE4, onAccent: 0x0B0B0D, alarm: 0xFF6B76, alarmFill: 0xD90429, onAlarm: 0xFFFFFF),
    Theme(id: "silver-light", label: "theme_silver_light", light: true,
          bg: 0xE9ECEF, surface: 0xDDE1E5, line: 0x666D76, muted: 0x454B53, text: 0x23262B, strong: 0x000000, accent: 0x4A5059, onAccent: 0xFFFFFF, alarm: 0x98001B, alarmFill: 0xC0001F, onAlarm: 0xFFFFFF),
    Theme(id: "crimson", label: "theme_crimson", light: false,
          bg: 0x16060A, surface: 0x240A11, line: 0x9A5A66, muted: 0xD0A3AC, text: 0xF0DDE0, strong: 0xFFFFFF, accent: 0xFF4D5E, onAccent: 0x16060A, alarm: 0xFF6B76, alarmFill: 0xD90429, onAlarm: 0xFFFFFF),
    Theme(id: "crimson-light", label: "theme_crimson_light", light: true,
          bg: 0xFFF7F8, surface: 0xFDEAEC, line: 0x9B6B72, muted: 0x6E474E, text: 0x3D2227, strong: 0x1C0A0D, accent: 0xA3001F, onAccent: 0xFFFFFF, alarm: 0xA8001C, alarmFill: 0xC4001F, onAlarm: 0xFFFFFF),
    Theme(id: "midnight", label: "theme_midnight", light: false,
          bg: 0x050A1A, surface: 0x0D1530, line: 0x4F66A8, muted: 0x98A8DC, text: 0xDBE2FF, strong: 0xFFFFFF, accent: 0x8DA2FF, onAccent: 0x050A1A, alarm: 0xFF6B76, alarmFill: 0xD90429, onAlarm: 0xFFFFFF),
    Theme(id: "daylight", label: "theme_daylight", light: true,
          bg: 0xF8FAFD, surface: 0xEAF0F8, line: 0x6B7D99, muted: 0x4C5B73, text: 0x1F2A3D, strong: 0x0A1220, accent: 0x1D4ED8, onAccent: 0xFFFFFF, alarm: 0xB00020, alarmFill: 0xD90429, onAlarm: 0xFFFFFF),
    Theme(id: "ocean", label: "theme_ocean", light: false,
          bg: 0x04161B, surface: 0x09262E, line: 0x2F8290, muted: 0x8FCBD4, text: 0xDCF8FC, strong: 0xFFFFFF, accent: 0x4FE3F5, onAccent: 0x04161B, alarm: 0xFF7A83, alarmFill: 0xD90429, onAlarm: 0xFFFFFF),
    Theme(id: "ocean-light", label: "theme_ocean_light", light: true,
          bg: 0xF3FBFC, surface: 0xE2F3F5, line: 0x4F858C, muted: 0x30636A, text: 0x14363B, strong: 0x041A1D, accent: 0x00687A, onAccent: 0xFFFFFF, alarm: 0xB00020, alarmFill: 0xD90429, onAlarm: 0xFFFFFF),
    Theme(id: "forest", label: "theme_forest", light: false,
          bg: 0x06140C, surface: 0x0D2416, line: 0x3A8558, muted: 0x94C9A8, text: 0xE2F8EA, strong: 0xFFFFFF, accent: 0x6FE89B, onAccent: 0x06140C, alarm: 0xFF6B76, alarmFill: 0xD90429, onAlarm: 0xFFFFFF),
    Theme(id: "meadow", label: "theme_meadow", light: true,
          bg: 0xF6FBF6, surface: 0xE7F3E8, line: 0x5E8464, muted: 0x3F6146, text: 0x1D3322, strong: 0x08170C, accent: 0x1C6B34, onAccent: 0xFFFFFF, alarm: 0xB00020, alarmFill: 0xD90429, onAlarm: 0xFFFFFF),
    Theme(id: "amber", label: "theme_amber", light: false,
          bg: 0x140D02, surface: 0x231806, line: 0x8A7030, muted: 0xD0B677, text: 0xF7EAD0, strong: 0xFFFFFF, accent: 0xFFC247, onAccent: 0x140D02, alarm: 0xFF6B76, alarmFill: 0xD90429, onAlarm: 0xFFFFFF),
    Theme(id: "sand", label: "theme_sand", light: true,
          bg: 0xFBF7EE, surface: 0xF2EAD8, line: 0x8A7650, muted: 0x665532, text: 0x382E1A, strong: 0x171105, accent: 0x85560A, onAccent: 0xFFFFFF, alarm: 0xA8001C, alarmFill: 0xC4001F, onAlarm: 0xFFFFFF),
    Theme(id: "violet", label: "theme_violet", light: false,
          bg: 0x120A22, surface: 0x1F1239, line: 0x7A5FC0, muted: 0xBDA9EA, text: 0xEFE6FF, strong: 0xFFFFFF, accent: 0xC9A0FF, onAccent: 0x120A22, alarm: 0xFF6B76, alarmFill: 0xD90429, onAlarm: 0xFFFFFF),
    Theme(id: "lavender", label: "theme_lavender", light: true,
          bg: 0xFAF8FF, surface: 0xEFEAFC, line: 0x7B6CA6, muted: 0x574A80, text: 0x2E2549, strong: 0x130C26, accent: 0x6432B8, onAccent: 0xFFFFFF, alarm: 0xB00020, alarmFill: 0xD90429, onAlarm: 0xFFFFFF),
    Theme(id: "terminal", label: "theme_terminal", light: false,
          bg: 0x010A04, surface: 0x05180C, line: 0x238A47, muted: 0x62C786, text: 0xB9FFD0, strong: 0xE8FFF0, accent: 0x38FF86, onAccent: 0x010A04, alarm: 0xFF6B76, alarmFill: 0xD90429, onAlarm: 0xFFFFFF),
    Theme(id: "mono", label: "theme_mono", light: false,
          bg: 0x101010, surface: 0x1C1C1C, line: 0x707070, muted: 0xA8A8A8, text: 0xE0E0E0, strong: 0xFFFFFF, accent: 0xEEEEEE, onAccent: 0x101010, alarm: 0xFF6B76, alarmFill: 0xD90429, onAlarm: 0xFFFFFF),
    Theme(id: "contrast-dark", label: "theme_contrast_dark", light: false,
          bg: 0x000000, surface: 0x0D0D0D, line: 0xC8C8C8, muted: 0xE0E0E0, text: 0xF2F2F2, strong: 0xFFFFFF, accent: 0xFFFF00, onAccent: 0x000000, alarm: 0xFF8A8A, alarmFill: 0xD90429, onAlarm: 0xFFFFFF),
    Theme(id: "contrast-light", label: "theme_contrast_light", light: true,
          bg: 0xFFFFFF, surface: 0xF2F2F2, line: 0x333333, muted: 0x222222, text: 0x111111, strong: 0x000000, accent: 0x0000A0, onAccent: 0xFFFFFF, alarm: 0x8B0000, alarmFill: 0xB00000, onAlarm: 0xFFFFFF),
]

/// A stored value that is not a theme of the catalogue falls back to the main one.
public func themeChoice(_ stored: String?) -> String {
    guard let stored, stored == themeAuto || themes.contains(where: { $0.id == stored }) else { return defaultTheme }
    return stored
}

/// The theme to draw for a choice.
public func resolveTheme(_ choice: String, systemDark: Bool) -> Theme {
    let id = choice != themeAuto ? themeChoice(choice) : systemDark ? defaultTheme : defaultTheme + "-light"
    return themes.first { $0.id == id } ?? themes[0]
}
