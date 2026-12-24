// =============================================================================
// SYNWAVE - Air.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// Arm, go on air and stop, as SYNWAVE-SERVER offers them. Nothing here talks to the network.

import Foundation

/// How an order goes. Only `confirmed` means that a later reading of the unit said so.
public enum Phase: Equatable, Sendable { case requested, confirmed, unconfirmed, refused }

public enum OrderKind: Equatable, Sendable { case arm, activate }

public enum Destination: String, CaseIterable, Sendable { case load = "LOAD", antenna = "ANTENNA" }

public struct AirOrder: Equatable, Sendable {
    public let kind: OrderKind
    public let phase: Phase
    public let detail: String

    public init(_ kind: OrderKind, _ phase: Phase, detail: String = "") {
        self.kind = kind
        self.phase = phase
        self.detail = detail
    }
}

/// An arming in force and what a person confirms to go on air.
public struct Arming: Equatable, Sendable {
    public let id: String
    public let digest: String
    public let destination: String
    public let warnings: [String]
    public let expiresAt: String
}

public let disarmedReady = "DISARMED_READY"
public let armedMuted = "ARMED_MUTED"
public let onAir = "TX_ACTIVE"

/// The transmitter as the broadcast page shows it; `state` is the canonical state.
public struct Air: Equatable, Sendable {
    public var state = ""
    public var order: AirOrder?
    public var stop: Phase?
    public var arming: Arming?
    public var bootId = ""

    public init() {}

    /// True when there is something to stop, so the button stays at hand on every page.
    public var live: Bool { state == armedMuted || state == onAir || order?.phase == .requested }
}

/// `transmitter` is the view of the server; a confirmation that the state no longer shows is not repeated.
public func airOf(_ transmitter: JSON, bootId: String) -> Air {
    var air = Air()
    air.bootId = bootId
    air.state = transmitter["canonical_state"].text
    let request = transmitter["tx_request"]
    if request.object != nil {
        let kind: OrderKind = request["kind"].text == "activate" ? .activate : .arm
        let holds = air.state == onAir || (kind == .arm && air.state == armedMuted)
        let phase: Phase
        switch request["status"].text {
        case "REQUESTED": phase = .requested
        case "CONFIRMED": phase = holds ? .confirmed : .unconfirmed
        case "REFUSED": phase = .refused
        default: phase = .unconfirmed
        }
        air.order = AirOrder(kind, phase, detail: request["detail"].textOrNil ?? "")
    }
    switch muteOf(transmitter) {
    case .requested: air.stop = .requested
    case .confirmed: air.stop = .confirmed
    case .unconfirmed, .unknown: air.stop = .unconfirmed
    default: air.stop = nil
    }
    let arm = transmitter["arm"]
    let summary = arm["summary"]
    if air.state == armedMuted && summary.object != nil {
        let arming = Arming(
            id: arm["arm_id"].text, digest: arm["summary_digest"].text, destination: summary["destination"].text,
            warnings: summary["warnings"].strings, expiresAt: arm["expires_at"].text)
        if !arming.id.isEmpty && !arming.digest.isEmpty && !arming.destination.isEmpty { air.arming = arming }
    }
    return air
}

public func armCommand(generation: Int64, bootId: String, destination: Destination) -> Command {
    Command(
        "/api/v1/transmitter/arm-request", "transmitter.arm", "transmitter",
        .object(["config_generation": .int(generation), "boot_id": .string(bootId), "destination": .string(destination.rawValue)]))
}

public func activateCommand(_ arming: Arming) -> Command {
    Command(
        "/api/v1/transmitter/activate-request", "transmitter.activate", "transmitter",
        .object(["arm_id": .string(arming.id), "summary_digest": .string(arming.digest)]))
}

public func stopCommand() -> Command { Command("/api/v1/transmitter/stop", "transmitter.stop", "transmitter") }
