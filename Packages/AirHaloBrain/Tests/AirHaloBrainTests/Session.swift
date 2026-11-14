import AirHaloBrain

extension BrainSettings {
    static var trackpadStyle: BrainSettings {
        var settings = BrainSettings()
        settings.pointerMode = .relative
        return settings
    }
}

/// Runs a scripted session through an engine at 30 fps.
struct Session {
    let engine: GestureEngine
    var time: Double = 0
    var commands: [Command] = []
    var lastHalo: HaloState = .hidden
    let fps: Double = 30
    let aspect = 16.0 / 9.0

    init(settings: BrainSettings = BrainSettings()) {
        engine = GestureEngine(settings: settings)
    }

    /// Feeds `duration` seconds of frames; `hands` gets the progress 0...1 through this segment.
    mutating func run(_ duration: Double, _ hands: (Double) -> [DemoHand]) {
        let frames = max(Int((duration * fps).rounded()), 1)
        for i in 0..<frames {
            let progress = Double(i + 1) / Double(frames)
            time += 1 / fps
            let frame = HandFrame(timestamp: time, aspect: aspect, hands: hands(progress).map { $0.make() })
            let out = engine.process(frame)
            commands += out.commands
            lastHalo = out.halo
        }
    }

    mutating func hold(_ duration: Double, _ hand: DemoHand) {
        run(duration) { _ in [hand] }
    }

    mutating func engage(at center: Vec2 = Vec2(0.9, 0.5)) {
        hold(0.5, .openPalm(at: center))
        commands.removeAll()
    }

    var summary: CommandSummary { CommandSummary(commands) }

    var totalMove: Vec2 {
        commands.reduce(Vec2.zero) { sum, command in
            if case let .move(dx, dy) = command { return sum + Vec2(dx, dy) }
            return sum
        }
    }
}
