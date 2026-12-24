# SYNWAVE-IOS architecture

The iPhone application to supervise and control SYNWAVE, a port of the Android one.

It is a client of SYNWAVE-SERVER with no access to hardware buses. It speaks only HTTPS, and critical orders are never queued while there is no connection.

Flow: Phone (iPhone) -> SYNWAVE-IOS (client) -> SYNWAVE-SERVER (public API).

## On air

The broadcast page alone arms and goes on air (`/api/v1/transmitter/arm-request`, then `activate-request` with the arming and the digest of the summary that was read), each confirmed by a person, only when `GET /api/v1/capabilities` says `arm`. The output is the dummy load unless the person chooses the antenna. An order is sent once, needs a reading no older than ten seconds and, without an answer, stays unconfirmed. `/api/v1/transmitter/stop` needs no confirmation; its button is fixed at the foot of the broadcast page. While the station is armed or on air the stop button is at the foot of every screen, for who may stop, and inside the confirmation dialogs (stopping closes the dialog as cancelled); away from the station pages the transmitter is read every three seconds with a signed in session, and only while the application is open. No other order starts or enables a transmission.

## Streaming stations

The stations page reads `GET /api/stations` every second while it is open and plays one station with `GET /api/stations/{id}/listen` (16 bit PCM, 48 kHz, stereo), with the session or the typed token, the same certificate check, and only while the page is open. The meters stay empty and say there is no data for a level the service does not give and for a reading that has stopped arriving, the station being heard has its meters at the top, a meter shows the RMS level as a bar and the peak as a mark held for 1.5 s that then falls 20 dB a second, amber from -18 dBFS and red from -6, and a server without the route is told as such. The application adds, changes and removes no station: that stays in SYNWAVE-STUDIO.

## Today

A SwiftUI application and the Swift package `SynwaveCore` with its rules: saved servers, the state of the link and of a request to mute RF, sign-in with the roles of the server, the themes of SYNWAVE and eight languages. It has the pages of status, programme, alarms, settings, system, updates and backup, with the same confirmations as the Android application, and phone notices of new alarms while it is open. Only the broadcast page leads to a transmission: arm and then go on air, two confirmed orders of the operator role, on a server with arming switched on (today with a simulated supervisor only); no such order is sent again on its own, and a stop button that needs no confirmation stays in view. Unit tests run on macOS and the application is built for the iPhone simulator in GitHub Actions; a manual workflow builds it unsigned. Nothing has been tried on an iPhone or on SYNWAVE hardware. A DAB+ stations page shows each streaming station of the server with its source, texts, level meters and alarms, and plays one on the phone while the page is open; stations are added and changed in SYNWAVE-STUDIO.

![Architecture](../images/architecture.svg)
