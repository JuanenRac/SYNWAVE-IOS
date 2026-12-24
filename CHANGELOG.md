# Changelog

All notable changes to this project are documented here.

## [Unreleased]

- README (eight languages): brought up to date from the shared sources, with the number of automated tests.

## [0.0.1] - First version

### Added

- iPhone app in SwiftUI, a port of SYNWAVE-ANDROID, with its rules in the Swift package `SynwaveCore`: saved servers, the address over the equipment network and over the Wi-Fi of the wall screen, the certificate fingerprint, the state of the link and of a request to mute RF, the themes of SYNWAVE and eight languages.
- Sign-in with user name, password and one-time code, the roles of the server (the auditor included) and a sign-in remembered in the Keychain, off by default.
- Status, programme (audio, DAB, RDS, manual override and timetable), alarms, settings and system pages, with the permissions of the server and the same confirmations as the Android application. A typed token only reads, an auditor only sees the audit, and no order starts a transmission.
- Updates and backup for the roles the server allows, installation and return confirmed twice, and phone notices of new error or critical alarms while the application is open, off until asked for.
- Only HTTPS: unlike the Android application, plain HTTP is refused for every address.
- Unit tests that run on macOS, a build for the iPhone simulator in every run and a manual workflow that builds it unsigned. Nothing has been tried on an iPhone or on hardware.
