# Changelog

All notable changes to this project are documented here.

## [Unreleased]

- Project manifest: maturity `functional` and evidence `simulator`, shown by the README files and the banner. Tried with automated tests and simulation, not on real hardware.

### Added

- DAB+ stations page: the meters show "no data" when the service gives no level or the reading has stopped arriving, never an old level as a live one, and the station being heard has its meters at the top of the page. The meters are drawn as in a studio, with a dBFS scale, green, amber and red zones, a smooth RMS bar and a held peak that falls, inside a panel for each station in the colours of the theme. Eight languages and tests. Not tried on a device.
- DAB+ streaming stations page: each station of the server with the source in use, stream title and text on the receiver, level meters, alarms and the multiplex, read every second, and listening to one station on the phone while the page is open. Stations are added and changed in SYNWAVE-STUDIO; nothing here transmits. It needs a server with the station service (`/api/stations`). Eight languages and tests. Not tried on a device.
- A confirmation alert covers the screen, so it carries the stop button too, under the same conditions. Stopping from it closes it as cancelled: what it asked about is not done. Not tried on a device.
- The stop button is at the foot of every screen (the first one, account, updates, backup, help and about too) while the station is armed or on air, for who may stop, and it takes room from the page without covering it. Away from the station pages the state of the transmitter is read every three seconds, with a signed in session only and only while the application is open. Not tried on a device.
- Broadcast page: arm and go on air as two orders of the operator role, each confirmed by a person, with the output (dummy load by default, or antenna), the arming summary and every order shown as requested, confirmed by a reading, not confirmed or rejected. No order to arm or to go on air is ever sent again on its own. It works only with a server that has arming switched on, today with a simulated supervisor only; eight languages and tests. Not tried on a device.
- A stop button that needs no confirmation, fixed at the foot of the broadcast page and of the other station pages while the transmitter is armed or on air. A stop pressed while another order is on its way is sent again after it.
- Status page: without the time reference, whoever may arm can renew the time left, for FM only, after a confirmation, in the eight languages. The server refuses it while DAB is enabled; nothing is armed or transmitted. It needs a server with that route.

### Fixed

- The status page shows the canonical state of the transmitter in place of the old one, which stays at stopped while the unit is armed or on air.

### Changed

- README (eight languages): brought up to date from the shared sources, with the number of automated tests.

## [0.0.1] - First version

### Added

- iPhone app in SwiftUI, a port of SYNWAVE-ANDROID, with its rules in the Swift package `SynwaveCore`: saved servers, the address over the equipment network and over the Wi-Fi of the wall screen, the certificate fingerprint, the state of the link and of a request to mute RF, the themes of SYNWAVE and eight languages.
- Sign-in with user name, password and one-time code, the roles of the server (the auditor included) and a sign-in remembered in the Keychain, off by default.
- Status, programme (audio, DAB, RDS, manual override and timetable), alarms, settings and system pages, with the permissions of the server and the same confirmations as the Android application. A typed token only reads, an auditor only sees the audit, and no order starts a transmission.
- Updates and backup for the roles the server allows, installation and return confirmed twice, and phone notices of new error or critical alarms while the application is open, off until asked for.
- Only HTTPS: unlike the Android application, plain HTTP is refused for every address.
- Unit tests that run on macOS, a build for the iPhone simulator in every run and a manual workflow that builds it unsigned. Nothing has been tried on an iPhone or on hardware.
