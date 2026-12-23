// =============================================================================
// SYNWAVE - ResourceTests.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The eight languages, the themes and the facts the project description repeats.

import XCTest
@testable import SynwaveCore

private func placeholders(_ text: String) -> [String] {
    var found: [String] = []
    for number in 1...9 where text.contains("{\(number)}") { found.append("\(number)") }
    return found
}

private func luminance(_ colour: UInt32) -> Double {
    let parts = [16, 8, 0].map { shift -> Double in
        let unit = Double((colour >> UInt32(shift)) & 0xFF) / 255
        return unit <= 0.04045 ? unit / 12.92 : pow((unit + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
}

private func contrast(_ a: UInt32, _ b: UInt32) -> Double {
    let x = luminance(a)
    let y = luminance(b)
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}

private func colours(_ theme: Theme) -> [String: UInt32] {
    [
        "bg": theme.bg, "surface": theme.surface, "line": theme.line, "muted": theme.muted, "text": theme.text, "strong": theme.strong,
        "accent": theme.accent, "on-accent": theme.onAccent, "alarm": theme.alarm, "alarm-fill": theme.alarmFill, "on-alarm": theme.onAlarm,
    ]
}

/// The folder of the repository, from the place of this file.
private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

private func text(_ name: String) throws -> String {
    try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)
}

final class ResourceTests: XCTestCase {
    func testTheEightLanguagesHaveTheSameKeysAndPlaceholders() {
        let english = Strings.load("en")
        XCTAssertGreaterThan(english.count, 200)
        for language in languages {
            let table = Strings.load(language)
            XCTAssertEqual(Set(table.keys), Set(english.keys), language)
            for (key, value) in table {
                XCTAssertFalse(value.isEmpty, "\(language) \(key)")
                XCTAssertFalse(value.contains("%1$"), "\(language) \(key)")
                XCTAssertEqual(placeholders(value), placeholders(english[key] ?? ""), "\(language) \(key)")
            }
        }
    }

    func testTheLanguageOfThePhone() {
        XCTAssertEqual(languageCode(["es-ES", "en"]), "es")
        XCTAssertEqual(languageCode(["zh-Hans-CN"]), "zh")
        XCTAssertEqual(languageCode(["pt-BR"]), "pt")
        XCTAssertEqual(languageCode(["nl", "fr-CA"]), "fr")
        XCTAssertEqual(languageCode([]), "en")
    }

    func testAValueIsNeverTakenForAPlaceholder() {
        let strings = Strings("en")
        XCTAssertEqual(strings("signed_in_as", "{2}", "admin"), "Signed in as {2} (admin)")
        XCTAssertEqual(strings["no_such_key"], "no_such_key")
    }

    func testTheWordsOfTheNoticesAndRolesExist() {
        let table = Strings.load("en")
        let notices: [Notice] = [
            .codeRequired, .wrongLogin, .tooMany, .noAccounts, .unexpected, .expired, .forbidden, .refused, .unreachable, .certificate,
            .noNetwork, .tooLarge, .upToDate, .planReady, .started, .done, .notOffered,
        ]
        for notice in notices { XCTAssertNotNil(table[notice.rawValue], notice.rawValue) }
        for role in ["viewer", "operator", "engineer", "service", "administrator", "auditor", "x"] { XCTAssertNotNil(table[roleKey(role)], role) }
        for theme in themes { XCTAssertNotNil(table[theme.label], theme.id) }
    }

    func testTheThemesAreTheOnesOfStudio() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "themes", withExtension: "json", subdirectory: "Fixtures"))
        let catalogue = try XCTUnwrap(JSON.parse(String(contentsOf: url, encoding: .utf8)))
        let listed = catalogue["themes"].array
        XCTAssertEqual(listed.count, themes.count)
        for (theme, entry) in zip(themes, listed) {
            XCTAssertEqual(entry["id"].text, theme.id)
            XCTAssertEqual(entry["tokens"].object?.count, 11, theme.id)
            for (name, value) in colours(theme) {
                XCTAssertEqual(UInt32(entry["tokens"][name].text.dropFirst(), radix: 16), value, "\(theme.id) \(name)")
            }
        }
        XCTAssertEqual(catalogue["default"].text, defaultTheme)
    }

    func testEveryThemeHasEnoughContrast() {
        for theme in themes {
            for ground in [theme.bg, theme.surface] {
                for ink in [theme.strong, theme.text, theme.muted, theme.alarm] {
                    XCTAssertGreaterThanOrEqual(contrast(ink, ground), 4.5, theme.id)
                }
                XCTAssertGreaterThanOrEqual(contrast(theme.line, ground), 3, theme.id)
                XCTAssertGreaterThanOrEqual(contrast(theme.accent, ground), 3, theme.id)
            }
            XCTAssertGreaterThanOrEqual(contrast(theme.onAccent, theme.accent), 4.5, theme.id)
            XCTAssertGreaterThanOrEqual(contrast(theme.onAlarm, theme.alarmFill), 4.5, theme.id)
            XCTAssertEqual(luminance(theme.bg) > 0.5, theme.light, theme.id)
        }
    }

    func testTheChoiceOfTheme() {
        XCTAssertEqual(themeChoice(nil), defaultTheme)
        XCTAssertEqual(themeChoice("no-such-theme"), defaultTheme)
        XCTAssertEqual(themeChoice(themeAuto), themeAuto)
        XCTAssertEqual(resolveTheme(themeAuto, systemDark: true).id, "synwave")
        XCTAssertEqual(resolveTheme(themeAuto, systemDark: false).id, "synwave-light")
        XCTAssertEqual(resolveTheme("ocean", systemDark: false).id, "ocean")
    }

    func testTheProjectStatesTheVersionOfTheManifestAndAllowsNoPlainHttp() throws {
        let manifest = try XCTUnwrap(JSON.parse(text("synwave.project.json")))
        let project = try text("project.yml")
        XCTAssertTrue(project.contains("CFBundleShortVersionString: \"\(manifest["version"].text)\""))
        XCTAssertTrue(project.contains("MARKETING_VERSION: \"\(manifest["version"].text)\""))
        XCTAssertFalse(project.contains("NSAllowsArbitraryLoads"))
        XCTAssertFalse(project.contains("NSAllowsLocalNetworking"))
    }
}
