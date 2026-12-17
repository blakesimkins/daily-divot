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
    /// Physics steps run since the last strike (a swipe is recorded at this count, for replays).
    public private(set) var shotSteps = 0
    /// The club of the shot in play.
    public private(set) var shotClub: Club = .driver
    /// The swipe made on the shot in play: direction (1 backspin, -1 topspin) and the step it came at.
    public private(set) var shotSwipe: (dir: Int, step: Int)?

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
        shotSteps = 0
        shotClub = club
        shotSwipe = nil
    }

    /// Swipe spin onto the shot in flight (see `Physics.swipe`). Returns the strength applied, 0 if it doesn't count.
    @discardableResult
    public mutating func swipe(dir: Int) -> Double {
        let k = Physics.swipe(hole, &ball, club: shotClub, dir: dir)
        if k > 0 { shotSwipe = (dir, shotSteps) }
        return k
    }

    /// Run up to `steps` physics steps. Returns the outcome when the shot ends.
    public mutating func advance(steps: Int) -> ShotOutcome? {
        for _ in 0..<steps {
            shotSteps += 1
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
    public mutating func play(club: Club, power: Double, yaw: Double, swipe: (dir: Int, step: Int)? = nil, trailEvery: Int = 0) -> ShotEvent {
        strike(club: club, power: power, yaw: yaw)
        var trail: [Vec3] = []
        var n = 0
        while true {
            if let s = swipe, s.step == n { self.swipe(dir: s.dir) }
            shotSteps += 1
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
    /// Mid-air swipe: 1 backspin, -1 topspin, nil none.
    public var spinDir: Int?
    /// Physics steps after the strike when the swipe came.
    public var spinStep: Int?
    public init(club: Club, power: Double, yaw: Double, spinDir: Int? = nil, spinStep: Int? = nil) {
        self.club = club; self.power = power; self.yaw = yaw; self.spinDir = spinDir; self.spinStep = spinStep
    }

    /// The shape posted to the server: [club, power, yaw] or [club, power, yaw, dir, step].
    public var array: [Double] {
        var a = [Double(club.rawValue), power, yaw]
        if let d = spinDir, let s = spinStep { a += [Double(d), Double(s)] }
        return a
    }

    public init?(array a: [Double]) {
        guard a.count >= 3, let c = Club(rawValue: Int(a[0])) else { return nil }
        self.init(club: c, power: a[1], yaw: a[2])
        if a.count >= 5 { spinDir = Int(a[3]); spinStep = Int(a[4]) }
    }

    public var swipe: (dir: Int, step: Int)? { spinDir.flatMap { d in spinStep.map { (d, $0) } } }
}

public enum Replay {
    /// Replays a hole's shots and returns the score, or nil if the inputs don't finish the hole.
    public static func score(_ hole: Hole, shots: [ShotInput]) -> Int? {
        var play = HolePlay(hole: hole)
        for s in shots {
            if play.finished { return nil }
            play.play(club: s.club, power: s.power, yaw: s.yaw, swipe: s.swipe)
        }
        return play.finished ? play.strokes : nil
    }
}
