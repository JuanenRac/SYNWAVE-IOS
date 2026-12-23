// swift-tools-version:5.9
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// SYNWAVE-IOS - the rules of the iPhone app (server link, account, models, languages, themes) in a package with no UIKit or
// SwiftUI, so they are tested without a phone.
import PackageDescription

let package = Package(
    name: "SynwaveCore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "SynwaveCore", targets: ["SynwaveCore"])],
    targets: [
        .target(name: "SynwaveCore", resources: [.copy("Resources/i18n")]),
        .testTarget(name: "SynwaveCoreTests", dependencies: ["SynwaveCore"], resources: [.copy("Fixtures")]),
    ]
)
