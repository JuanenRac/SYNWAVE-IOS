# Changelog

All notable changes to this project are documented here.

## [Unreleased]

## [0.0.1] - First version

### Added

- iPhone app in SwiftUI, a port of SYNWAVE-ANDROID, with its rules in the Swift package `SynwaveCore`: saved servers, the address over the equipment network and over the Wi-Fi of the wall screen, the certificate fingerprint, the state of the link and of a request to mute RF, the themes of SYNWAVE and eight languages.
- Sign-in with user name, password and one-time code, the roles of the server (the auditor included) and a sign-in remembered in the Keychain, off by default.
- Only HTTPS: unlike the Android application, plain HTTP is refused for every address.
- Unit tests that run on macOS, a build for the iPhone simulator in every run and a manual workflow that builds it unsigned. Nothing has been tried on an iPhone or on hardware.
