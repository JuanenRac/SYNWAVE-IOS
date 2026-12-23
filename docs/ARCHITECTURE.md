# SYNWAVE-IOS architecture

The iPhone application to supervise and control SYNWAVE, a port of the Android one.

It is a client of SYNWAVE-SERVER with no access to hardware buses. It speaks only HTTPS, and critical orders are never queued while there is no connection.

Flow: Phone (iPhone) -> SYNWAVE-IOS (client) -> SYNWAVE-SERVER (public API).

## Today

A SwiftUI application and the Swift package `SynwaveCore` with its rules: saved servers, the state of the link and of a request to mute RF, sign-in with the roles of the server, the themes of SYNWAVE and eight languages. It has the pages of status, programme, alarms, settings, system, updates and backup, with the same confirmations as the Android application, and phone notices of new alarms while it is open. Unit tests run on macOS and the application is built for the iPhone simulator in GitHub Actions; a manual workflow builds it unsigned. Nothing has been tried on an iPhone or on SYNWAVE hardware.

![Architecture](../images/architecture.svg)
