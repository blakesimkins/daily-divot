import AVFoundation

/// A few very quiet sounds, made in code: the strike, the first landing and the ball dropping
/// into the cup. Uses the "ambient" audio session, so the phone's silent switch mutes it and it
/// mixes with music. Turn it off in the menu.
@MainActor
enum Sound {
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "dd.sound") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "dd.sound") }
    }

    enum Effect: CaseIterable { case drive, putt, land, cup, pin }

    private static let rate = 44_100.0
    private static var engine: AVAudioEngine?
    private static var players: [Effect: AVAudioPlayerNode] = [:]
    private static var buffers: [Effect: AVAudioPCMBuffer] = [:]

    static func play(_ e: Effect, volume: Double = 1) {
        guard enabled else { return }
        if engine == nil { start() }
        guard let engine, let node = players[e], let buf = buffers[e] else { return }
        if !engine.isRunning { try? engine.start() }
        // Still stopped (an interruption, or no audio hardware right now): playing a node on a
        // stopped engine raises an Objective-C exception and crashes the app, so stay quiet.
        guard engine.isRunning else { return }
        node.volume = Float(max(0, min(1, volume)))
        node.scheduleBuffer(buf, at: nil, options: .interrupts)
        if !node.isPlaying { node.play() }
    }

    /// After the system resets media services, the old engine and nodes are dead: build new ones next time.
    private static var resetObserver: NSObjectProtocol?

    private static func start() {
        if resetObserver == nil {
            resetObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification,
                                                                   object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    Sound.engine?.stop()
                    Sound.engine = nil
                    Sound.players = [:]
                    Sound.buffers = [:]
                }
            }
        }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let eng = AVAudioEngine()
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return }
        for e in Effect.allCases {
            let n = AVAudioPlayerNode()
            eng.attach(n)
            eng.connect(n, to: eng.mainMixerNode, format: fmt)
            players[e] = n
            buffers[e] = render(e, fmt)
        }
        eng.mainMixerNode.outputVolume = 0.55
        try? eng.start()
        engine = eng
    }

    /// Short synthesized sounds: decaying sines plus a little soft noise. Nothing musical, nothing long.
    private static func render(_ e: Effect, _ fmt: AVAudioFormat) -> AVAudioPCMBuffer? {
        let len: Double = e == .cup ? 0.32 : e == .pin ? 0.4 : 0.12
        let n = Int(len * rate)
        guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n)), let out = buf.floatChannelData?[0] else { return nil }
        buf.frameLength = AVAudioFrameCount(n)
        var rng = SystemRandomNumberGenerator()
        var lp = 0.0
        func tone(_ t: Double, _ f: Double, _ decay: Double) -> Double { sin(2 * .pi * f * t) * exp(-t * decay) }
        for i in 0..<n {
            let t = Double(i) / rate
            let noise = Double.random(in: -1...1, using: &rng)
            var v = 0.0
            switch e {
            case .drive:
                // A soft "thock": a quick click on a short, low body.
                lp += (noise - lp) * 0.35
                v = 0.5 * tone(t, 330, 55) + 0.25 * tone(t, 1900, 260) + 0.35 * lp * exp(-t * 140)
            case .putt:
                v = 0.45 * tone(t, 1250, 90) + 0.25 * tone(t, 2500, 160)
            case .land:
                lp += (noise - lp) * 0.08
                v = 0.6 * tone(t, 120, 45) + 0.5 * lp * exp(-t * 60)
            case .pin:
                // A light metal "tink" off the flagstick, ringing briefly.
                v = 0.35 * tone(t, 2650, 14) + 0.2 * tone(t, 4120, 22) + 0.12 * tone(t, 1530, 18)
            case .cup:
                // Hollow clunk, then two smaller rattles.
                v = 0.45 * tone(t, 520, 28) + 0.3 * tone(t, 790, 34)
                for (d, a) in [(0.09, 0.5), (0.16, 0.28)] where t > d {
                    v += a * (0.35 * tone(t - d, 600, 60) + 0.2 * tone(t - d, 910, 70))
                }
            }
            let fadeIn = min(1, t / 0.002)
            out[i] = Float(v * fadeIn * 0.6)
        }
        return buf
    }
}
