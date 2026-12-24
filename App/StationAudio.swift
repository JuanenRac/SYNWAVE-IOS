// =============================================================================
// SYNWAVE - StationAudio.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// The sound of one station on this phone, read from the server with the session or the token. Only while the page is open.

import AVFoundation
import SynwaveCore

/// More than this waiting to be played is dropped, so that the delay does not grow.
private let aheadMax = AVAudioFrameCount(audioRate * 1.5)

/// The engine of one listening; its state is only touched on its own queue.
private final class Sound: @unchecked Sendable {
    private let queue = DispatchQueue(label: "station-audio")
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: audioRate, channels: 2)!
    private var cutter = FrameCutter()
    private var waiting: AVAudioFrameCount = 0
    private var closed = false

    func open() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback)
        try session.setActive(true)
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try engine.start()
        node.play()
    }

    func feed(_ piece: Data) {
        queue.async { [self] in
            guard !closed else { return }
            let (left, right) = cutter.cut(piece)
            let count = AVAudioFrameCount(left.count)
            guard count > 0, waiting < aheadMax, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count),
                  let channels = buffer.floatChannelData else { return }
            buffer.frameLength = count
            left.withUnsafeBufferPointer { channels[0].update(from: $0.baseAddress!, count: left.count) }
            right.withUnsafeBufferPointer { channels[1].update(from: $0.baseAddress!, count: right.count) }
            waiting += count
            node.scheduleBuffer(buffer) { [self] in queue.async { self.waiting -= min(self.waiting, count) } }
        }
    }

    func close() {
        queue.async { [self] in
            guard !closed else { return }
            closed = true
            node.stop()
            engine.stop()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

@MainActor
final class PhonePlayer: StationPlayer {
    private var stream: ByteStream?
    private var sound: Sound?

    func start(_ target: Target, bearer: String, station: Int, ended: @escaping @MainActor (Bool) -> Void) {
        stop()
        let sound = Sound()
        do { try sound.open() } catch {
            ended(true)
            return
        }
        self.sound = sound
        stream = ByteStream(
            target: target, route: "/api/stations/\(station)/listen", bearer: bearer, data: { sound.feed($0) },
            ended: { failed in Task { @MainActor in ended(failed) } })
        if stream == nil { ended(true) }
    }

    func stop() {
        stream?.cancel()
        stream = nil
        sound?.close()
        sound = nil
    }
}
