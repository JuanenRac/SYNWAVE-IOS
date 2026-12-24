// =============================================================================
// SYNWAVE - StationController.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// What the pages of the station show and ask. No order is kept to be sent later.

import Combine
import Foundation

/// Where the pages ask, and with what: a signed in account, or a typed token that only reads.
public struct Access: Equatable, Sendable {
    public let target: Target
    public let bearer: String
    public let signedIn: Bool

    public init(target: Target, bearer: String, signedIn: Bool) {
        self.target = target
        self.bearer = bearer
        self.signedIn = signedIn
    }
}

public func accessOf(_ session: Session?, token: String, fallback: Target?) -> Access? {
    if let session { return Access(target: session.target, bearer: session.token, signedIn: true) }
    if let fallback, isToken(token) { return Access(target: fallback, bearer: token, signedIn: false) }
    return nil
}

public enum StationTopic: Sendable { case station, broadcast, programme, alarms, settings, system, stations }

@MainActor
public final class StationController: ObservableObject {
    @Published public private(set) var me: Me?
    @Published public private(set) var station: StationState?
    /// The transmitter as the broadcast page shows it, from the same reading as `station`.
    @Published public private(set) var air = Air()
    /// True only when the server says that arming is switched on.
    @Published public private(set) var armOffered = false
    /// The order to arm or to go on air that this phone sent and the server has not answered with its view.
    @Published private var sent: AirOrder?
    @Published private var sending = false
    /// A stop on its way, or one the server did not take; nil when the reading tells how it goes.
    @Published public private(set) var stopPhase: Phase?
    private var stops = 0
    @Published public private(set) var readings: [Reading] = []
    /// The DAB+ streaming stations; nil until they have been read.
    @Published public private(set) var stations: StationsView?
    /// True when the server has no streaming stations at all: an older one.
    @Published public private(set) var stationsMissing = false
    /// True when the station service did not answer the last time: what is shown may be old.
    @Published public private(set) var stationsSilent = false
    /// The station heard on this phone, or nil.
    @Published public private(set) var listening: Int?
    @Published public private(set) var listenFailed = false
    /// When the stations were last read.
    public private(set) var stationsAt: TimeInterval?
    private var listens = 0
    @Published public private(set) var alarms: [Alarm] = []
    @Published public private(set) var events: [StationEvent] = []
    /// False until the alarms of the current server have been read.
    @Published public private(set) var alarmsRead = false
    @Published public private(set) var programme: Programme?
    @Published public private(set) var preview: [ProgrammeChange] = []
    @Published public private(set) var timetable: Timetable?
    @Published public private(set) var settings: [SettingValue]?
    @Published public private(set) var transaction: ConfigTransaction?
    @Published public private(set) var info: SystemInfo?
    @Published public private(set) var log: [String] = []
    @Published public private(set) var audit: [String] = []
    @Published public private(set) var auditCheck: AuditCheck?
    /// True when the server has no check of the audit chain.
    @Published public private(set) var auditUnchecked = false
    @Published public private(set) var notice: Notice?
    @Published public private(set) var detail = ""
    @Published public private(set) var busy = false

    private let api: StationApi
    private let clock: () -> TimeInterval
    private let expired: () -> Void
    private let player: StationPlayer?
    private var access: Access?
    private var stationAt: TimeInterval?
    /// Kept until the server has the transaction, so that asking again cannot create a second one.
    private var txnId = StationController.newTxnId()
    private var epoch = 0
    private var reading = false
    private var watching = false
    private var watchingAir = false

    public init(api: StationApi, clock: @escaping () -> TimeInterval, expired: @escaping () -> Void, player: StationPlayer? = nil) {
        self.player = player
        self.api = api
        self.clock = clock
        self.expired = expired
    }

    private static func newTxnId() -> String { "ios-" + newIdentifier().prefix(16) }

    /// True when there is nothing to ask with: signed out and no token.
    public var signedOut: Bool { access == nil }

    /// Another server, account or token: nothing read from the old one is kept.
    public func use(_ next: Access?) {
        if next == access { return }
        access = next
        epoch += 1
        stopListening()
        listenFailed = false
        stations = nil
        stationsMissing = false
        stationsSilent = false
        stationsAt = nil
        me = nil
        station = nil
        stationAt = nil
        air = Air()
        armOffered = false
        sent = nil
        sending = false
        stopPhase = nil
        readings = []
        alarms = []
        alarmsRead = false
        watching = false
        watchingAir = false
        events = []
        programme = nil
        preview = []
        timetable = nil
        settings = nil
        transaction = nil
        info = nil
        log = []
        audit = []
        auditCheck = nil
        auditUnchecked = false
        busy = false
        reading = false
        txnId = Self.newTxnId()
        clearNotice()
    }

    public func clearNotice() {
        notice = nil
        detail = ""
    }

    /// What the screen may offer. The server decides again on every request.
    public func may(_ permission: String) -> Bool {
        guard let me else { return false }
        return me.permissions.contains(permission) && (permission == Permission.read || access?.signedIn == true)
    }

    /// The account reads the audit and may not read the status.
    public var auditOnly: Bool {
        guard let permissions = me?.permissions else { return false }
        return permissions.contains(Permission.audit) && !permissions.contains(Permission.read)
    }

    /// The server program is only for a signed in administrator.
    public var administrator: Bool { access?.signedIn == true && me?.role == "administrator" }

    /// False when the last reading of the transmitter is too old to act on.
    public func fresh() -> Bool {
        guard let stationAt else { return false }
        return clock() - stationAt <= staleAfter
    }

    public func stationsFresh() -> Bool {
        guard !stationsSilent, let stationsAt else { return false }
        return clock() - stationsAt <= staleAfter
    }

    /// Starts to hear the station, or stops when it is the one being heard. It only reads.
    public func listen(_ id: Int) {
        guard let at = access else { return }
        let again = listening == id
        stopListening()
        listenFailed = false
        if again || !may(Permission.read) { return }
        listens += 1
        let mine = listens
        listening = id
        guard let player else {
            listening = nil
            listenFailed = true
            return
        }
        player.start(at.target, bearer: at.bearer, station: id) { [weak self] failed in
            guard let self, mine == self.listens else { return }
            self.listening = nil
            self.listenFailed = failed
        }
    }

    public func stopListening() {
        listens += 1
        listening = nil
        player?.stop()
    }

    private func readStations(_ at: Access, _ mine: Int) async {
        guard mine == epoch else { return }
        let answered = await api.read(at.target, bearer: at.bearer, route: "/api/stations")
        guard mine == epoch else { return }
        if case .refused(let reason) = answered {
            if reason == "NOT_FOUND" {
                stationsMissing = true
                return
            }
            if reason.contains("stations_not_answering") {
                stationsSilent = true
                return
            }
        }
        done(mine, answered) {
            stations = stationsOf($0.data)
            stationsMissing = false
            stationsSilent = false
            stationsAt = clock()
        }
    }

    @discardableResult
    private func done<T>(_ mine: Int, _ answered: Answered<T>, _ ok: (T) -> Void) -> Bool {
        guard mine == epoch else { return false }
        switch answered {
        case .ok(let value):
            ok(value)
            return true
        case .expired: notice = .expired
        case .forbidden: notice = .forbidden
        case .refused(let reason):
            if reason == "NOT_FOUND" {
                notice = .notOffered
            } else {
                detail = reason
                notice = .refused
            }
        case .none(let lost): notice = Notice(lost)
        }
        if case .expired = answered, access?.signedIn == true { expired() }
        return false
    }

    @discardableResult
    private func get(_ at: Access, _ mine: Int, _ route: String, _ keep: (Envelope) -> Void) async -> Bool {
        guard mine == epoch else { return false }
        let answered = await api.read(at.target, bearer: at.bearer, route: route)
        return done(mine, answered, keep)
    }

    /// Reads what a page shows. One reading at a time: a slow server is not asked again on top.
    public func refresh(_ what: StationTopic) async {
        guard let at = access, !reading else { return }
        reading = true
        let mine = epoch
        defer { if mine == epoch { reading = false } }
        if me == nil {
            guard await get(at, mine, "/api/v1/me", { me = meOf($0.data) }) else { return }
        }
        await load(at, mine, what)
    }

    /// Reads only the alarms, for the notices. A failure says nothing: the pages tell what cannot be reached.
    public func watchAlarms() async {
        guard let at = access, !watching, !auditOnly else { return }
        watching = true
        let mine = epoch
        let answered = await api.read(at.target, bearer: at.bearer, route: "/api/v1/alarms")
        guard mine == epoch else { return }
        if case .ok(let envelope) = answered { keepAlarms(envelope) }
        watching = false
    }

    /// Reads only the transmitter, so that the stop button can appear on any screen. A failure says nothing.
    public func watchAir() async {
        guard let at = access, at.signedIn, !watchingAir, !auditOnly else { return }
        watchingAir = true
        let mine = epoch
        defer { if mine == epoch { watchingAir = false } }
        if me == nil {
            let who = await api.read(at.target, bearer: at.bearer, route: "/api/v1/me")
            guard mine == epoch, case .ok(let envelope) = who else { return }
            me = meOf(envelope.data)
        }
        guard me != nil, !auditOnly else { return }
        let before = stops
        let answered = await api.read(at.target, bearer: at.bearer, route: "/api/v1/system")
        // A reading asked before a stop or an order must not undo what their answers say.
        guard mine == epoch, before == stops, !sending, stopPhase != .requested, case .ok(let envelope) = answered else { return }
        keepStation(envelope)
    }

    private func keepStation(_ envelope: Envelope) {
        station = stationOf(envelope.data)
        air = airOf(envelope.data["transmitter"], bootId: envelope.bootId)
        stationAt = clock()
    }

    private func keepAlarms(_ envelope: Envelope) {
        alarms = alarmsOf(envelope.data)
        alarmsRead = true
    }

    private func readAudit(_ at: Access, _ mine: Int) async {
        guard may(Permission.audit), mine == epoch else { return }
        await get(at, mine, "/api/v1/audit/events") { audit = Array(auditOf($0.data).suffix(100)) }
        guard mine == epoch else { return }
        let answered = await api.read(at.target, bearer: at.bearer, route: "/api/v1/audit/verify")
        if case .refused("NOT_FOUND") = answered {
            if mine == epoch {
                auditCheck = nil
                auditUnchecked = true
            }
        } else {
            done(mine, answered) {
                auditCheck = auditCheckOf($0.data)
                auditUnchecked = false
            }
        }
    }

    private func load(_ at: Access, _ mine: Int, _ what: StationTopic) async {
        if auditOnly {
            if what == .system { await readAudit(at, mine) }
            return
        }
        let alive = await get(at, mine, "/api/v1/system") {
            keepStation($0)
            // A reading that works again takes away the word that it did not.
            if notice == .unreachable || notice == .noNetwork { clearNotice() }
        }
        guard alive else { return }
        switch what {
        case .stations:
            await readStations(at, mine)
        case .broadcast:
            guard mine == epoch else { return }
            let answered = await api.read(at.target, bearer: at.bearer, route: "/api/v1/capabilities")
            // A server without the route has no arming to offer: nothing to report.
            if case .refused("NOT_FOUND") = answered { return }
            done(mine, answered) { armOffered = $0.data["arm"].flag }
        case .station:
            await get(at, mine, "/api/v1/telemetry") { readings = readingsOf($0.data) }
            await get(at, mine, "/api/v1/alarms") { keepAlarms($0) }
        case .programme:
            await get(at, mine, "/api/v1/programme") { programme = programmeOf($0.data) }
            await get(at, mine, "/api/v1/programme/timetable") { timetable = timetableOf($0.data) }
            await get(at, mine, "/api/v1/programme/preview?days=7") { preview = previewOf($0.data) }
        case .alarms:
            var boot = ""
            await get(at, mine, "/api/v1/alarms") {
                keepAlarms($0)
                boot = $0.bootId
            }
            if !boot.isEmpty {
                await get(at, mine, "/api/v1/events?boot_id=\(segment(boot))&sequence=0") { events = eventsOf($0.data) }
            }
        case .settings:
            await get(at, mine, "/api/v1/configs") { settings = currentSettingsOf($0.data) }
            guard let open = transaction, !stepsFor(open.state).isEmpty else { return }
            await get(at, mine, "/api/v1/config-transactions/\(segment(open.id))") { transaction = transactionOf($0.data) }
        case .system:
            if administrator {
                await get(at, mine, "/api/admin/system") { info = systemInfoOf($0.data) }
                await get(at, mine, "/api/admin/system/logs") { log = Array(logLinesOf($0.data).suffix(100)) }
            }
            await readAudit(at, mine)
        }
    }

    /// Sends one order, now or not at all. `urgent` is the request to mute: it does not wait for another order or for a
    /// fresh reading.
    private func order(
        _ command: Command, _ permission: String, _ after: StationTopic, urgent: Bool = false, ok: (JSON) -> Void = { _ in }
    ) async {
        guard let at = access, let actor = me?.actor else { return }
        if !may(permission) || (!urgent && (busy || !fresh())) { return }
        let mine = epoch
        busy = true
        clearNotice()
        let answered = await api.send(at.target, bearer: at.bearer, actor: actor, command: command)
        let sent = done(mine, answered) {
            notice = .done
            if $0.data["resource"].object != nil { ok($0.data["resource"]) }
        }
        if mine == epoch { busy = false }
        if sent { await refresh(after) }
    }

    /// How the last order to arm or to go on air goes: what this phone knows first, then what the server says.
    public var lastOrder: AirOrder? { sent ?? air.order }

    /// True while there is, or may be, something to stop.
    public var stopShown: Bool { air.live || sending || sent?.phase == .unconfirmed }

    /// Whether the stop button is on a screen (`topic` is nil outside the pages of the station): always on the broadcast
    /// page, and on every other screen while there is something to stop. Outside the pages of the station only for who
    /// may stop.
    public func stopShown(on topic: StationTopic?) -> Bool { topic == .broadcast || (stopShown && (topic != nil || mayStop)) }

    /// True when there is a session to stop with. The server decides again on the request.
    public var mayStop: Bool { access?.signedIn == true && (me == nil || may(Permission.inhibit)) }

    public func canArm() -> Bool {
        may(Permission.arm) && armOffered && fresh() && !sending && air.state == disarmedReady && air.order?.phase != .requested
    }

    public func canActivate(_ arming: Arming) -> Bool {
        may(Permission.transmit) && armOffered && fresh() && !sending && air.order?.phase != .requested
            && air.arming?.id == arming.id && air.arming?.digest == arming.digest
    }

    /// The first step, on a person's confirmation.
    public func requestArm(_ destination: Destination) async {
        guard let generation = station?.generation, canArm() else { return }
        await airOrder(.arm, armCommand(generation: generation, bootId: air.bootId, destination: destination))
    }

    /// The second step: confirms the arming that the person has read, if it is still the one in force.
    public func requestActivate(_ arming: Arming) async {
        if canActivate(arming) { await airOrder(.activate, activateCommand(arming)) }
    }

    /// Sends one order to arm or to go on air, once. Without an answer it stays unconfirmed: it is never sent again.
    private func airOrder(_ kind: OrderKind, _ command: Command) async {
        guard let at = access, let actor = me?.actor else { return }
        let mine = epoch
        let before = stops
        sending = true
        sent = AirOrder(kind, .requested)
        stopPhase = nil
        clearNotice()
        let answered = await api.send(at.target, bearer: at.bearer, actor: actor, command: command)
        if mine == epoch {
            sending = false
            switch answered {
            case .ok(let envelope):
                air = airOf(envelope.data["resource"], bootId: air.bootId)
                sent = nil
            case .refused(let reason): sent = AirOrder(kind, .refused, detail: reason)
            case .none: sent = AirOrder(kind, .unconfirmed)
            case .expired, .forbidden: sent = AirOrder(kind, .refused)
            }
        }
        done(mine, answered) { _ in }
        // A stop pressed while this order was on its way may have arrived first: it is asked again.
        if stops != before { await sendStop(at, actor, mine) }
        await refresh(.broadcast)
    }

    /// Stops with a question open: the question is answered with `no`, so what it asked about is not done.
    public func stopInsteadOf(_ no: () -> Void) async {
        no()
        await stopEmission()
    }

    /// Stops: no confirmation, no wait for another order or for a fresh reading. It can only take RF away.
    public func stopEmission() async {
        guard let at = access, mayStop else { return }
        var actor = me?.actor
        let mine = epoch
        stops += 1
        sent = nil
        stopPhase = .requested
        clearNotice()
        if actor == nil { await get(at, mine, "/api/v1/me") { actor = meOf($0.data).actor } }
        if let actor {
            await sendStop(at, actor, mine)
        } else if mine == epoch {
            stopPhase = .unconfirmed
        }
        await refresh(.broadcast)
    }

    private func sendStop(_ at: Access, _ actor: String, _ mine: Int) async {
        let answered = await api.send(at.target, bearer: at.bearer, actor: actor, command: stopCommand())
        if mine == epoch {
            switch answered {
            case .ok(let envelope):
                air = airOf(envelope.data["resource"], bootId: air.bootId)
                stopPhase = nil
            case .none: stopPhase = .unconfirmed
            case .refused, .expired, .forbidden: stopPhase = .refused
            }
        }
        done(mine, answered) { _ in }
    }

    /// Asks to mute. It can only take RF away.
    public func requestMute() async { await order(muteCommand(), Permission.inhibit, .station, urgent: true) }

    /// The order of a person, once confirmed. The server refuses it while a DAB channel is enabled.
    public func renewHoldover() async {
        if station?.referenceLost == true { await order(renewHoldoverCommand(), Permission.arm, .station) }
    }

    public func acknowledge(_ alarm: Alarm) async {
        if alarm.acknowledgedBy == nil { await order(acknowledgeCommand(alarm.id), Permission.acknowledge, .alarms) }
    }

    public func clearFault(_ alarm: Alarm) async {
        if alarm.active && alarm.latched { await order(clearFaultCommand(alarm.id), Permission.clearFault, .alarms) }
    }

    public func override(_ fields: Fields, minutes: Int?) async {
        if !fields.isEmpty && (minutes.map { (1...10_080).contains($0) } ?? true) {
            await order(overrideCommand(fields, minutes: minutes), Permission.programme, .programme)
        }
    }

    public func release() async { await order(releaseCommand(), Permission.programme, .programme) }

    /// `table` is the timetable the edit was made on: the server refuses it when another one is in force.
    public func save(_ table: Timetable, _ entry: Entry, remove: Bool = false) async {
        if !remove && !isComplete(entry) { return }
        await order(
            timetableCommand(baseRevision: table.revision, timetable: table.with(entry, remove: remove)), Permission.configure, .programme)
    }

    /// False when the rows cannot be sent.
    @discardableResult
    public func create(_ rows: [SettingRow]) async -> Bool {
        guard let values = settingsFrom(rows), let generation = station?.generation else { return false }
        await order(createCommand(txnId: txnId, baseGeneration: generation, settings: values), Permission.configure, .settings) {
            transaction = transactionOf($0)
        }
        return true
    }

    public func step(_ step: String) async {
        guard let open = transaction, stepsFor(open.state).contains(step) else { return }
        await order(stepCommand(txnId: open.id, step: step), Permission.configure, .settings) { transaction = transactionOf($0) }
    }

    /// Leaves a finished transaction and allows a new one.
    public func nextTransaction() {
        guard let transaction, stepsFor(transaction.state).isEmpty else { return }
        self.transaction = nil
        txnId = Self.newTxnId()
    }

    public func restart() async {
        guard let at = access, administrator, info?.restartAvailable == true, !busy, fresh() else { return }
        let mine = epoch
        busy = true
        clearNotice()
        let answered = await api.restart(at.target, bearer: at.bearer)
        done(mine, answered) { _ in notice = .done }
        if mine == epoch { busy = false }
    }
}
