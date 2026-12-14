import Foundation

/// Plays one hole shot by shot with the same rules as the web game:
/// penalty drops, automatic tap-ins and a 10-stroke maximum.
public struct HolePlay: Sendable {
    public static let maxStrokes = 10
    public static let tapInDistance = 2.6

    public let hole: Hole
    public private(set) var ball: Ball
    public private(set) var strokes = 0
    public private(set) var finished = false
    public private(set) var lastRest: Vec3

    public init(hole: Hole, resumeAt: Vec3? = nil, strokes: Int = 0) {
        self.hole = hole
        let start = resumeAt ?? Vec3(hole.tee.x, hole.tee.y + Ball.radius, hole.tee.z)
        var b = Ball(at: start)
        Shots.settle(hole, &b)
        ball = b
        lastRest = b.position
        self.strokes = strokes
    }

    public struct ShotEvent: Sendable {
        public var outcome: ShotOutcome
        public var penalty: Bool
        public var tapIn: Bool
        public var pickedUp: Bool
        public var yards: Int
        public var yardsToPin: Int
        /// Ball positions sampled every `trailEvery` physics steps, for drawing or replays.
        public var trail: [Vec3]
    }

    public var yardsToPin: Int { Int(hyp(hole.cup.x - ball.position.x, hole.cup.z - ball.position.z).rounded()) }

    /// Begin a shot. Call `advance` until it returns an event, or use `play` to run it to the end.
    public mutating func strike(club: Club, power: Double, yaw: Double) {
        precondition(!finished)
        lastRest = ball.position
        Shots.strike(hole, &ball, club: club, power: clamp(power, 0, 1), yaw: yaw)
        strokes += 1
    }

    /// Run up to `steps` physics steps. Returns the outcome when the shot ends.
    public mutating func advance(steps: Int) -> ShotOutcome? {
        for _ in 0..<steps {
            if let r = Physics.step(hole, &ball) { return r }
        }
        return nil
    }

    /// Apply the rules once a shot has ended.
    public mutating func finish(_ outcome: ShotOutcome, trail: [Vec3] = []) -> ShotEvent {
        var ev = ShotEvent(outcome: outcome, penalty: false, tapIn: false, pickedUp: false, yards: 0, yardsToPin: 0, trail: trail)
        ball.velocity = .zero
        if outcome == .holed {
            finished = true
            return ev
        }
        if outcome == .water || outcome == .lava || outcome == .out {
            strokes += 1
            ev.penalty = true
            Shots.drop(hole, &ball, lastRest: lastRest)
        }
        Shots.settle(hole, &ball)
        if hyp(ball.position.x - hole.cup.x, ball.position.z - hole.cup.z) < HolePlay.tapInDistance && Shots.onGreen(hole, ball) {
            strokes += 1
            ev.tapIn = true
            ev.outcome = .holed
            finished = true
            return ev
        }
        ev.yards = Int(hyp(ball.position.x - lastRest.x, ball.position.z - lastRest.z).rounded())
        ev.yardsToPin = yardsToPin
        if strokes >= HolePlay.maxStrokes {
            strokes = HolePlay.maxStrokes
            ev.pickedUp = true
            finished = true
        }
        return ev
    }

    /// Hit and simulate a whole shot instantly (for tests, bots and server replays).
    @discardableResult
    public mutating func play(club: Club, power: Double, yaw: Double, trailEvery: Int = 0) -> ShotEvent {
        strike(club: club, power: power, yaw: yaw)
        var trail: [Vec3] = []
        var n = 0
        while true {
            if let r = Physics.step(hole, &ball) { return finish(r, trail: trail) }
            n += 1
            if trailEvery > 0 && n % trailEvery == 0 { trail.append(ball.position) }
            if n > 240 * 40 { return finish(.rest, trail: trail) }
        }
    }
}

/// A recorded shot. A whole round is just a list of these, which a server can replay to verify a score.
public struct ShotInput: Codable, Equatable, Sendable {
    public var club: Club
    public var power: Double
    public var yaw: Double
    public init(club: Club, power: Double, yaw: Double) { self.club = club; self.power = power; self.yaw = yaw }
}

public enum Replay {
    /// Replays a hole's shots and returns the score, or nil if the inputs don't finish the hole.
    public static func score(_ hole: Hole, shots: [ShotInput]) -> Int? {
        var play = HolePlay(hole: hole)
        for s in shots {
            if play.finished { return nil }
            play.play(club: s.club, power: s.power, yaw: s.yaw)
        }
        return play.finished ? play.strokes : nil
    }
}
