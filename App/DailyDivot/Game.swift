import Foundation
import Observation
import DivotCore

/// One round of nine holes, driven by DivotCore. Mirrors the web game's flow:
/// aim (pull down to swing), flight (fixed 240 Hz physics), hole out, next hole.
@MainActor @Observable
final class Game {
    enum Phase: Equatable { case aiming, flying, holing, holeCard, finished }

    struct Toast: Equatable {
        var title: String
        var subtitle: String
        var id = UUID()
    }

    private(set) var course: Course
    /// "daily" plays today's world (the eight worlds take turns, one a day); otherwise a world id to practise.
    private(set) var worldID: String
    /// Test mode (launch argument -autoplay): the game plays itself, hole after hole, world after world,
    /// so every course can be looked at and screenshotted without a finger on the screen.
    @ObservationIgnored let autoplay = ProcessInfo.processInfo.arguments.contains("-autoplay")
    @ObservationIgnored private var autoT = 0.0
    private(set) var holeIndex = 0
    private(set) var cards: [Int] = []
    /// The hole being played. Not observed: while the ball flies it changes on every physics step
    /// (2-12 times a frame), and observing it rebuilt the whole HUD each time. Views read
    /// `playView`, a summary that changes only when something they show changes.
    @ObservationIgnored private(set) var play: HolePlay { didSet { syncPlayView() } }
    /// What views show from `play`, updated whenever `play` changes (see `syncPlayView`).
    private(set) var playView = PlayView()
    /// Bumped when `play` is replaced by a new hole, so views refresh even if the summary
    /// otherwise looks the same (same hole replayed with different conditions, for example).
    @ObservationIgnored private var playGeneration = 0

    struct PlayView: Equatable {
        var generation = 0
        var strokes = 0
        var finished = false
        /// Frozen while the ball flies (the pill is hidden then); updated when it stops.
        var yardsToPin = 0
        var lie: Surface = .fair
        /// The ball is up and hasn't touched down yet: the only window for a mid-air swipe.
        /// Changes once or twice a shot, unlike `airborne`, which flickers on every bounce.
        var swipeWindow = false
    }

    private func syncPlayView() {
        var v = playView
        v.generation = playGeneration
        v.strokes = play.strokes
        v.finished = play.finished
        v.swipeWindow = play.ball.airborne && !play.ball.landed
        if phase != .flying {
            v.yardsToPin = play.yardsToPin
            v.lie = play.ball.lie
        }
        if v != playView { playView = v }
    }
    /// The club button the player picked. The game has three: driver, iron and putter.
    private(set) var choice: ClubChoice = .driver
    /// The DivotCore club actually swung. Close to the pin (or in a bunker) the iron
    /// hits DivotCore's high-lofted wedge shot, so it climbs higher and stops sooner.
    var club: Club { choice.club(hole, ball) }
    /// The player's ball look, remembered between launches.
    var ballStyle: BallStyle = BallStyle(rawValue: UserDefaults.standard.string(forKey: "dd.ball") ?? "") ?? .classic {
        didSet { usingCustom = false; UserDefaults.standard.set(ballStyle.rawValue, forKey: "dd.ball") }
    }
    /// The player's own ball from the ball maker, remembered between launches.
    private(set) var customDesign: BallDesign = {
        if let v = SavedData.load(BallDesign.self, "dd.ballCustom") { return v }
        return BallDesign(body: "#3a86ff", accent: "#ffd23f", pattern: .band)
    }()
    private(set) var usingCustom = UserDefaults.standard.string(forKey: "dd.ball") == "custom"
    /// What the ball looks like right now: a preset, or the player's own.
    var ballDesign: BallDesign { usingCustom ? customDesign : ballStyle.design }

    func useCustomDesign(_ d: BallDesign) {
        customDesign = d
        if let data = try? JSONEncoder().encode(d) { UserDefaults.standard.set(data, forKey: "dd.ballCustom") }
        usingCustom = true
        UserDefaults.standard.set("custom", forKey: "dd.ball")
    }
    /// The player's club look (cosmetic only), remembered between launches.
    var clubStyle: ClubStyle = ClubStyle(rawValue: UserDefaults.standard.string(forKey: "dd.clubStyle") ?? "") ?? .classic {
        didSet { UserDefaults.standard.set(clubStyle.rawValue, forKey: "dd.clubStyle") }
    }
    /// The player's golfer face (looks only), remembered between launches and shown to friends on the leaderboard.
    var golfer: String = {
        // Test builds: `-golfer ID` picks a golfer at launch (for screenshots).
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-golfer"), i + 1 < args.count { UserDefaults.standard.set(args[i + 1], forKey: Golfer.defaultsKey) }
        return Golfer.saved
    }() {
        didSet {
            guard golfer != oldValue else { return }
            UserDefaults.standard.set(golfer, forKey: Golfer.defaultsKey)
            Task { await Leaderboard.shared.syncGolfer() }
        }
    }
    /// Holes, rounds, birdies and eagles so far, for unlocking club looks.
    private(set) var stats = PlayerStats.load()
    /// Practice conditions (wind, greens, rain), picked on the Courses screen. Never used on the
    /// daily course or a challenge: those always play standard so everyone's round is the same.
    var practiceConditions: Conditions = {
        guard let d = UserDefaults.standard.data(forKey: "dd.conditions"),
              let c = try? JSONDecoder().decode(Conditions.self, from: d) else { return .standard }
        return c
    }() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(practiceConditions), forKey: "dd.conditions") }
    }
    /// The practice conditions this round started with.
    private var roundConditions: Conditions = .standard
    /// Conditions on the hole being played.
    var conditions: Conditions { hole.conditions }
    /// Finished rounds, for the menu's past rounds and best scores.
    private(set) var roundLog: RoundLog = {
        #if DEBUG
        // Test builds: `-sampleRounds` shows a few made-up rounds in the menu (not saved).
        if ProcessInfo.processInfo.arguments.contains("-sampleRounds") { return RoundLog.sample() }
        #endif
        return RoundLog.load()
    }()
    /// A club look unlocked by the hole just finished, to announce on the hole card.
    private(set) var newlyUnlocked: ClubStyle?
    /// Badges the player has (looks and bragging only), and the ones first earned on this hole.
    private(set) var badges: BadgeBook = {
        var b = BadgeBook.load()
        b.backfill(from: PlayerStats.load(), on: CourseDate.today())
        b.save()
        return b
    }()
    private(set) var newBadges: [Badge] = []
    /// A comic-book word that pops up on a big hit ("WHACK!"), replaced by each new one.
    private(set) var comic: Comic?
    @ObservationIgnored private var comicT = 0.0
    @ObservationIgnored private var comicN = 0
    /// A splash or a spray of sand to show: where, what, and when (game clock).
    struct Puff { var x: Double, z: Double, kind: Kind, t0: Double, id = UUID(); enum Kind { case water, sand, lava } }
    @ObservationIgnored private(set) var puff: Puff?

    /// Game clock when the ball dropped, for the light beam out of the cup.
    @ObservationIgnored private(set) var holedClock = -100.0

    private func pop(_ list: [String]) {
        pop(Quips.pick(list), Quips.colors[comicN % Quips.colors.count])
    }

    private func pop(_ word: String, _ color: String) {
        comic = Comic(word: word, color: color, tilt: comicN % 2 == 0 ? -9 : 7)
        comicN += 1
        comicT = 0.95
    }

    /// Flagstick shake after the ball clanks off it (1 just hit, fades to 0).
    /// Written by SceneRig every frame and read by no view, so not observed.
    @ObservationIgnored var pinWobble = 0.0

    /// A celebration to show (confetti), replaced by each new one.
    private(set) var celebration: Celebration?
    private(set) var aimYaw = 0.0
    private(set) var phase: Phase = .aiming { didSet { syncPlayView() } }   // yards and lie catch up when the ball stops
    private(set) var toast: Toast?
    /// Power of the swing being pulled (0 when not pulling).
    private(set) var power = 0.0
    /// Pulled back, then eased back up: letting go now cancels the shot (HUD says so).
    private(set) var cancelArmed = false
    private(set) var powerYards = 0
    private(set) var powerIsRoll = false
    /// Peak height of the shot being pulled, in yards (0 for putts).
    private(set) var powerApex = 0
    var overview = false
    private(set) var showHint = !UserDefaults.standard.bool(forKey: "dd.hinted")

    // Frame-to-frame state that the HUD does not need to observe.
    @ObservationIgnored private(set) var introT = 0.0
    /// True while the opening fly-over of a hole plays (observed, so the hint appears after it).
    private(set) var inIntro = true
    @ObservationIgnored private var tAcc = 0.0
    @ObservationIgnored private var pendingAim = 0.0
    @ObservationIgnored private var holedT = 0.0
    @ObservationIgnored private var holeAnim: (x0: Double, z0: Double, y0: Double, t: Double)?
    @ObservationIgnored private var pickUpT = 0.0
    @ObservationIgnored private(set) var trail: [Vec3] = []
    @ObservationIgnored private var landed = true
    /// Where to draw the ball. Same as the physics ball except while dropping into the cup.
    @ObservationIgnored private(set) var ballDraw = Vec3.zero
    @ObservationIgnored private(set) var ballVisible = true
    @ObservationIgnored private(set) var time = 0.0
    @ObservationIgnored private var toastT = 0.0
    @ObservationIgnored private var drag: Drag?
    @ObservationIgnored private var lastSwing: Club = .driver
    @ObservationIgnored private var puttsThisHole = 0
    @ObservationIgnored private var heldOutcome: ShotOutcome?
    @ObservationIgnored private var heldT = 0.0
    @ObservationIgnored private var shotStartToCup = 0.0
    @ObservationIgnored private var closestToCup = 1e9
    /// One "Get it" per putt, and one bonk word per shot.
    @ObservationIgnored private var urgedThisShot = false
    @ObservationIgnored private var bonkedThisShot = false
    @ObservationIgnored private var shotStart = Vec3.zero
    private var shotLength: Double { hypot(play.ball.position.x - shotStart.x, play.ball.position.z - shotStart.z) }
    @ObservationIgnored var screenSize = CGSize(width: 390, height: 844)
    /// Bumped when a new hole needs its world built.
    private(set) var holeVersion = 0
    /// This hole is part of the player's first round on today's course, so it goes on the leaderboard.
    private(set) var holeCounts = false
    /// The friend challenge being played (worldID is then "challenge").
    private(set) var challenge: Challenge?
    /// Watching a finished challenge again, shot by shot: everyone's balls (yours too) replay in turn,
    /// nothing is hit, saved or counted.
    private(set) var replaying = false
    @ObservationIgnored private var replayLoaded = false
    /// The ball the camera stays with between shots of a replay.
    @ObservationIgnored private var lastWatched: Int?
    /// Set while the launch picture or the menu covers the course.
    @ObservationIgnored var onHold = false
    /// Friends' balls on this challenge hole (those who played it before you), replayed between your shots.
    @ObservationIgnored private(set) var rivals: [Rival] = []
    /// The friend whose shot is flying right now (the camera follows it), for the HUD's banner.
    private(set) var watching: String?
    @ObservationIgnored private var watchingIndex: Int?
    /// Who has the honors on this hole: "You" or a friend's name (challenges only).
    private(set) var honors: String?
    /// Friends' shots still to show, one entry (rival index) per shot.
    @ObservationIgnored private var watchQueue: [Int] = [] { didSet { if rivalsQueued != !watchQueue.isEmpty { rivalsQueued = !watchQueue.isEmpty } } }
    /// Friends' shots are waiting to be shown (observed, so the swing tip stays hidden till they've played).
    private(set) var rivalsQueued = false
    @ObservationIgnored private var watchDelay = 0.0
    @ObservationIgnored private var rivalAcc = 0.0
    /// After a friend holes out, a moment to read their score before the hole card comes up.
    @ObservationIgnored private var rivalHold = 0.0
    @ObservationIgnored private var rivalLoad = 0
    /// Every shot of this hole, for the leaderboard's replay check. Kept here, not in the shared Leaderboard:
    /// SwiftUI can make spare Game objects at any time, and those must not wipe the shots of the real one.
    @ObservationIgnored private var shots: [[Double]] = []
    /// Mid-air spin: where the finger went down while the ball flies, and whether this shot's one swipe is used.
    @ObservationIgnored private var flick: CGPoint?
    @ObservationIgnored private var swipedThisShot = false
    /// Until the player has swiped spin once, the flight shows how (on courses with swipe spin).
    private(set) var showSpinHint = !UserDefaults.standard.bool(forKey: "dd.spinHinted")
    /// The ball is in the air on a shot that can still take a swipe (for the spin hint).
    /// Not while an out-of-bounds or water result is on hold: the replay never reaches that step.
    var canSwipe: Bool { phase == .flying && heldOutcome == nil && hole.spinRules && lastSwing != .putter && !swipedThisShot && playView.swipeWindow }

    // MARK: first-time practice hole

    static let tutorialID = "tutorial"
    /// The coached practice hole from onboarding. Never saved, never on the leaderboard, no stats or badges.
    var tutorial: Bool { worldID == Game.tutorialID }
    /// Coach tips already done on the practice hole.
    private(set) var coachDone: Set<CoachStep> = []

    /// The coach's tip for this moment, if any. Each one shows only when it comes up.
    var coachTip: CoachStep? {
        guard tutorial, !inIntro, !overview else { return nil }
        switch phase {
        case .flying:
            return canSwipe && !coachDone.contains(.spin) && spinTipShots <= 2 ? .spin : nil
        case .aiming:
            guard pickUpT <= 0 else { return nil }
            if !coachDone.contains(.aim) { return .aim }
            if choice == .putter { return coachDone.contains(.putt) ? nil : .putt }
            return coachDone.contains(.club) ? nil : .club
        default:
            return nil
        }
    }

    /// Same practice hole every time: a calm par 4 on Pinecrest Links (driver, iron, putt).
    /// Pinecrest always has a pond or two, so pick the par 4 whose water sits furthest from the
    /// fairway and green: a first-timer shouldn't splash on their first swing.
    private static let tutorialPick: (Course, Int) = {
        let theme = Themes.byID("links")
        var best: (Course, Int)?
        var bestGap = -Double.infinity
        for n in 0..<6 {
            let c = Course(date: "2026-12-14", seed: divotHash("dimple:practice:\(n)"), theme: theme)
            for i in c.pars.indices where c.pars[i] == 4 {
                let h = c.hole(i)
                // Clear ground between each pond's edge and the line of play (fairway or green).
                var gap = Double.infinity
                for p in h.ponds {
                    for q in h.path { gap = min(gap, hypot(p.x - q.x, p.z - q.z) - p.r - h.fairwayHalfWidth) }
                    gap = min(gap, hypot(p.x - h.cup.x, p.z - h.cup.z) - p.r - h.greenRadius)
                }
                if gap > bestGap { bestGap = gap; best = (c, i) }
            }
        }
        return best ?? (Course(date: "2026-12-14", seed: divotHash("dimple:practice"), theme: theme), 0)
    }()
    private static func tutorialCourse() -> (Course, Int) { tutorialPick }
    /// Shots so far that showed the spin tip. It stops after two, swiped or not.
    @ObservationIgnored private var spinTipShots = 0

    /// Start (or restart) the practice hole. Today's round is left exactly as it was.
    func startTutorial() {
        challenge = nil
        replaying = false
        worldID = Game.tutorialID
        let (c, i) = Game.tutorialCourse()
        course = c
        coachDone = []
        spinTipShots = 0
        cards = []
        holeIndex = i
        startHole()
    }

    /// Practice hole done (or skipped): on to today's course.
    func endTutorial() {
        Onboarding.shared.finished()
        // The old one-line first-shot hints aren't needed after the coach.
        showHint = false
        UserDefaults.standard.set(true, forKey: "dd.hinted")
        playWorld("daily")
    }

    private struct Drag {
        var start: CGPoint
        var current: CGPoint
        var yaw0: Double
        var moved = false
        var turning = false
        /// Pulled back a real amount at some point; easing back near the start then cancels.
        var pulled = false
    }

    // Reading `playView` first makes views that use these refresh when the summary changes.
    var hole: Hole { _ = playView.generation; return play.hole }
    var strokes: Int { playView.strokes }
    var ball: Ball { _ = playView; return play.ball }
    var isDragging: Bool { drag != nil }
    // `power` is read first: it's observed, so the meter appears even when `drag` (not observed) is what changed.
    var isPulling: Bool { power > 0 && drag != nil && drag?.turning == false }
    var yardsToPin: Int { playView.yardsToPin }
    var totalPar: Int { course.totalPar }

    init() {
        let args = ProcessInfo.processInfo.arguments
        var w = UserDefaults.standard.string(forKey: "dd.world") ?? "daily"
        if let i = args.firstIndex(of: "-world"), i + 1 < args.count { w = args[i + 1] }
        // A world left open from before All Worlds was refunded starts on today's course.
        if !Store.shared.canPlay(w) { w = "daily" }
        worldID = w
        let c = Game.makeCourse(w)
        course = c
        play = HolePlay(hole: c.hole(0))
        syncPlayView()   // observers don't run for assignments in init
        if w == "daily", !autoplay { restoreDaily() } else { startHole() }
        // Closed during the practice hole (or a test launch with -practice): straight back to it,
        // so today's first hole doesn't flash up first.
        if Onboarding.resumesPractice { startTutorial() }
    }

    // MARK: today's round: played once, kept across app restarts

    /// Today's daily course is the real round: you get one go. Finished holes and the shots of the
    /// hole in play are saved, so closing the app (or starting over) can't give you a second try.
    private var dailyLocked: Bool { worldID == "daily" && !autoplay }

    static func dailyCards(_ date: String) -> [Int] {
        let d = UserDefaults.standard
        guard d.string(forKey: "dd.dailyDate") == date else { return [] }
        return d.array(forKey: "dd.dailyCards") as? [Int] ?? []
    }

    private static func dailyShots(_ date: String) -> [[Double]] {
        let d = UserDefaults.standard
        guard d.string(forKey: "dd.dailyDate") == date else { return [] }
        return d.array(forKey: "dd.dailyShots") as? [[Double]] ?? []
    }

    /// Finished holes of today's round while it's part-way through (nil if not started or done).
    static func savedDaily(_ date: String) -> [Int]? {
        let c = dailyCards(date)
        return c.isEmpty || c.count >= 9 ? (c.isEmpty && !dailyShots(date).isEmpty ? [] : nil) : c
    }

    /// Today's round is finished: no replays until tomorrow's course.
    var dailyDoneToday: Bool { Game.dailyCards(CourseDate.today()).count >= 9 }

    /// `holeDone`: the hole in play just ended, so its shots are no longer "in progress".
    private func saveDaily(holeDone: Bool = false) {
        if replaying { return }
        if let c = challenge, !autoplay {
            Challenges.shared.saveProgress(c.id, cards: cards, shots: holeDone ? [] : shots)
            return
        }
        guard dailyLocked else { return }
        UserDefaults.standard.set(course.date, forKey: "dd.dailyDate")
        UserDefaults.standard.set(cards, forKey: "dd.dailyCards")
        UserDefaults.standard.set(holeDone ? [] : shots, forKey: "dd.dailyShots")
        if cards.count >= 9 { Reminders.shared.schedule() }   // played today: no reminder this evening
    }

    /// Put today's round back exactly where it was: finished holes, then the shots already hit on
    /// the current hole are replayed so the ball sits where it stopped.
    private func restoreDaily() {
        restoreRound(saved: Game.dailyCards(course.date), hit: Game.dailyShots(course.date))
    }

    /// Same for a friend challenge: one go at each hole, kept across app restarts.
    private func restoreChallenge() {
        guard let c = challenge else { return }
        let p = Challenges.shared.progress(c.id)
        // After a reinstall only the server knows the holes already played.
        if p.cards.count < c.me.thru { restoreRound(saved: c.me.cards.prefix(c.me.thru).compactMap { $0 }, hit: []) }
        else { restoreRound(saved: p.cards, hit: p.shots) }
    }

    private func restoreRound(saved: [Int], hit: [[Double]]) {
        cards = Array(saved.prefix(9))
        if cards.count >= 9 {
            holeIndex = 8
            startHole()
            inIntro = false
            introT = 0
            holeCounts = true   // the finished card shows "today's round", not "practice"
            phase = .finished
            return
        }
        holeIndex = cards.count
        startHole()
        guard !hit.isEmpty else { return }
        for s in hit where !play.finished {
            guard let input = ShotInput(array: s) else { continue }
            play.play(club: input.club, power: input.power, yaw: input.yaw, swipe: input.swipe)
            shots.append(s)
        }
        saveDaily()
        ballDraw = play.ball.position
        aimYaw = Shots.suggestedYaw(hole, ball)
        choice = ClubChoice(Shots.suggestedClub(hole, ball))
        if play.finished { finishHole(play.strokes) }
    }

    /// Today's round is part-way through, so the menu offers Resume instead of a fresh start.
    var dailyInProgress: Bool {
        if worldID == "daily" { return phase != .finished && (!cards.isEmpty || playView.strokes > 0) }
        return Game.savedDaily(CourseDate.today()) != nil
    }

    /// Holes finished in today's round (for the Resume button).
    var dailyThru: Int { worldID == "daily" ? cards.count : Game.dailyCards(CourseDate.today()).count }

    /// Called when the app comes back to the front: past midnight, a finished (or untouched)
    /// daily round moves on to the new day's course.
    func checkNewDay() {
        guard dailyLocked, course.date != Game.makeCourse("daily").date else { return }
        if phase == .finished || (cards.isEmpty && play.strokes == 0) { playWorld("daily") }
    }

    /// Back to today's round where it was left.
    func resumeDaily() {
        if worldID == "daily" { return }
        if tutorial { Onboarding.shared.finished() }
        challenge = nil
        replaying = false
        worldID = "daily"
        if !autoplay { UserDefaults.standard.set("daily", forKey: "dd.world") }
        course = Game.makeCourse("daily")
        restoreDaily()
    }

    // MARK: flow

    private func startHole() {
        newlyUnlocked = nil
        newBadges = []
        // Autoplay only posts when pointed at a test server (-leaderboard URL).
        holeCounts = worldID == "daily" && (!autoplay || Leaderboard.testServer) && Leaderboard.shared.counts(date: course.date, hole: holeIndex)
        shots = []
        puttsThisHole = 0
        let h = course.hole(holeIndex)
        // Conditions are fixed for the whole round: picked when hole 1 starts, so changing them
        // mid-round can't turn an easy round into a "normal" one.
        if holeIndex == 0 || cards.isEmpty { roundConditions = practiceConditions }
        h.apply(worldID == "daily" || worldID == "challenge" ? .standard : tutorial ? Conditions(wind: .calm) : roundConditions)
        // Spin and the softer roll-out are on in practice at once; online courses follow the course date.
        if worldID != "daily" && worldID != "challenge" { h.useSpinRules() }
        playGeneration += 1
        play = HolePlay(hole: h)
        trail = []
        ballDraw = play.ball.position
        ballVisible = true
        holeAnim = nil
        holedT = 0
        pickUpT = 0
        aimYaw = Shots.suggestedYaw(hole, ball)
        choice = ClubChoice(Shots.suggestedClub(hole, ball))
        celebration = nil
        overview = false
        introT = 2.4
        inIntro = true
        phase = .aiming
        holeVersion += 1
        loadRivals()
        let w = hypot(hole.wind.x, hole.wind.z)
        let windText = w > 0.3 ? " · wind \(Game.mph(w)) mph" : ""
            + (hole.conditions.rain ? " · rain" : "") + (hole.conditions.greens == .firm ? " · firm greens" : hole.conditions.greens == .soft ? " · soft greens" : "")
        // Real courses also give the real hole's length.
        let len = Int(hole.length.rounded())
        let yards = course.real.map { "\(len) yds (\($0.holes[holeIndex].realYards) real)" } ?? "\(len) yards"
        if tutorial { showToast("Practice hole", "Par \(hole.par) · just for fun, it doesn't count"); return }
        showToast("Hole \(course.number(holeIndex))", "Par \(hole.par) · " + yards + windText)
    }

    func nextHole() {
        guard phase == .holeCard else { return }
        holeIndex += 1
        startHole()
    }

    static func makeCourse(_ world: String) -> Course {
        var today = CourseDate.today()
        #if DEBUG
        // Test builds: `-date 2026-12-18` plays another day's course.
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-date"), i + 1 < args.count { today = args[i + 1] }
        #endif
        if let rc = RealCourses.byID(world) { return Course(real: rc, date: today) }
        if world != "daily", let th = Themes.byID(world) {
            return Course(date: today, seed: divotHash(world + ":" + today), theme: th)
        }
        return Course(date: today)
    }

    /// Switch world (or back to today's) and start a fresh round there.
    func playWorld(_ world: String) {
        if tutorial && world != Game.tutorialID { Onboarding.shared.finished() }
        challenge = nil
        replaying = false
        worldID = world
        if !autoplay { UserDefaults.standard.set(world, forKey: "dd.world") }
        course = Game.makeCourse(world)
        if dailyLocked { restoreDaily() } else { newRound() }
    }

    /// Play (or carry on with) a friend challenge.
    func playChallenge(_ c: Challenge) {
        if tutorial { Onboarding.shared.finished() }
        challenge = c
        replaying = false
        worldID = "challenge"
        course = c.course
        restoreChallenge()
    }

    /// Watch a finished challenge again from hole 1: every player's shots, in honors order.
    func watchChallenge(_ c: Challenge) {
        if tutorial { Onboarding.shared.finished() }
        challenge = c
        replaying = true
        worldID = "challenge"
        course = c.course
        cards = []
        holeIndex = 0
        startHole()
    }

    /// Counts the Champ badge once for each challenge won.
    func creditChallengeWins(_ list: [Challenge]) {
        guard !autoplay else { return }
        var done = badges.champs ?? []
        var changed = false
        for c in list where c.status == "won" && !done.contains(c.id) {
            done.insert(c.id)
            badges.champs = done
            earn(.champ)
            changed = true
        }
        if changed { badges.save() }
    }

    func newRound() {
        // A challenge can't be started over either.
        if challenge != nil { if phase != .finished { restoreChallenge() }; return }
        // Today's course can't be started over: go back to where the round is instead.
        if dailyLocked { if phase != .finished { restoreDaily() }; return }
        if tutorial { startTutorial(); return }
        holeIndex = 0
        cards = []
        saveDaily()
        startHole()
    }

    private func finishHole(_ n: Int) {
        if replaying {
            cards.append(n)
            phase = cards.count >= 9 ? .finished : .holeCard
            return
        }
        if tutorial {
            // Nothing saved, nothing counted: just the "you're ready" card.
            cards.append(n)
            phase = .holeCard
            return
        }
        cards.append(n)
        saveDaily(holeDone: true)
        if !autoplay {
            let before = Set(ClubStyle.allCases.filter { $0.unlocked(stats) })
            stats.holes += 1
            let d = n - hole.par
            if d == -1 { stats.birdies += 1 }
            if n == 1 || d <= -2 { stats.eagles += 1 }
            if cards.count == course.pars.count {
                stats.rounds += 1
                if worldID == "daily" { _ = stats.finishedDaily(course.date) }
                roundLog.add(RoundRecord(date: course.date, world: worldID, theme: course.theme.id,
                                         strokes: cards.reduce(0, +), par: course.pars.reduce(0, +),
                                         cards: cards, finished: Date(),
                                         conditions: hole.conditions.isStandard ? nil : hole.conditions))
                roundLog.save()
                Reminders.shared.askAfterFirstRound()
            }
            stats.save()
            if n == 1 { earn(.ace) }
            if d == -1 { earn(.birdie) }
            if n == 1 || d <= -2 { earn(.eagle) }
            if stats.holes >= 27 { earn(.grinder, again: false) }
            if cards.count == course.pars.count {
                let toPar = cards.reduce(0, +) - course.pars.reduce(0, +)
                earn(.firstNine, again: false)
                if toPar < 0 { earn(.underPar) }
                if zip(cards, course.pars).allSatisfy({ $0 <= $1 }) { earn(.cleanCard) }
                if stats.rounds >= 3 { earn(.regular, again: false) }
                badges.worldsFinished.insert(course.theme.id)
                if Set(Themes.all.map(\.id)).isSubset(of: badges.worldsFinished) { earn(.worldTour, again: false) }
                let streak = stats.streak
                if streak >= 3 { earn(.streak3, again: false) }
                if streak >= 7 { earn(.streak7, again: false) }
                if streak >= 30 { earn(.streak30, again: false) }
            }
            badges.save()
            newlyUnlocked = ClubStyle.allCases.first { $0.unlocked(stats) && !before.contains($0) }
            if let u = newlyUnlocked { clubStyle = u }
        }
        phase = cards.count >= course.pars.count ? .finished : .holeCard
        if holeCounts { Leaderboard.shared.holeFinished(date: course.date, hole: cards.count - 1, strokes: n, shots: shots) }
        if let c = challenge, !autoplay { Challenges.shared.holeFinished(c.id, hole: cards.count - 1, strokes: n, shots: shots) }
    }

    // MARK: friends' balls (challenges)

    /// What the camera follows: a friend's ball while their shot is shown, otherwise yours.
    var camBall: Vec3 { (watchingIndex ?? (replaying ? lastWatched : nil)).map { rivals[$0].draw } ?? ballDraw }
    /// Which way the camera looks between shots: your aim, or (in a replay) from the last ball to the cup.
    var camAimYaw: Double {
        guard replaying, let i = lastWatched, i < rivals.count else { return aimYaw }
        let b = rivals[i].draw
        return atan2(hole.cup.x - b.x, hole.cup.z - b.z)
    }
    var camFlying: Bool { watchingIndex != nil || phase == .flying }
    var camVelocity: Vec3 { watchingIndex.map { rivals[$0].play.ball.velocity } ?? ball.velocity }
    var camYaw: Double { watchingIndex.map { rivals[$0].yaw } ?? aimYaw }
    /// Friends' shots are being shown, or are about to be: your swing waits for them (a tap skips them).
    var rivalsBusy: Bool { watchingIndex != nil || !watchQueue.isEmpty || rivalHold > 0 }

    /// On a challenge hole, fetch the shots of friends who've played it already and line their balls up.
    private func loadRivals() {
        rivals = []
        watchQueue = []
        watching = nil
        watchingIndex = nil
        honors = nil
        rivalHold = 0
        rivalLoad += 1
        replayLoaded = false
        lastWatched = nil
        if replaying { ballVisible = false }
        #if DEBUG
        // Test builds: `-ghosts` puts two made-up friends on every practice hole, to try this without a server.
        if challenge == nil, ProcessInfo.processInfo.arguments.contains("-ghosts") {
            honors = "Ghost"
            let fake = [("ghost1", "Ghost", 0.9), ("ghost2", "Casper", 1.08)].map { id, name, k in
                Challenges.HoleShots(id: id, name: name, strokes: 0, shots: Game.botShots(hole, k))
            }
            rivals = fake.enumerated().map { i, h in
                Rival(id: h.id, name: h.name, color: Rival.colors[i], shots: h.shots.compactMap(ShotInput.init(array:)),
                      strokes: h.shots.count, first: i == 0, hole: hole)
            }
            // `-ghosts -ghostReplay`: watch the two of them and a bot "You" play, as when watching a challenge again.
            if ProcessInfo.processInfo.arguments.contains("-ghostReplay") {
                replaying = true
                ballVisible = false
                rivals.append(Rival(id: "me", name: "You", color: "#ffffff", shots: Game.botShots(hole, 1).compactMap(ShotInput.init(array:)),
                                    strokes: 0, first: false, hole: hole))
                for k in 0..<(rivals.map(\.shots.count).max() ?? 0) {
                    for i in rivals.indices where k < rivals[i].shots.count { watchQueue.append(i) }
                }
                watchDelay = 0.5
                replayLoaded = true
                return
            }
            queueRivals()
            return
        }
        #endif
        guard let c = challenge, !autoplay else { return }
        let token = rivalLoad, n = holeIndex
        honors = honorsOrder(c).first.map { $0 == myID(c) ? "You" : name(of: $0, c) }
        let all = replaying
        Task { @MainActor in
            let list = await Challenges.shared.holeShots(c.id, hole: n + 1, all: all)
            guard token == rivalLoad else { return }
            if all {
                // Nothing loaded (offline or server trouble): don't treat an empty hole as finished,
                // which would post a 0 on the card. Say so and try again shortly.
                if list.isEmpty {
                    showToast("Couldn't load this hole", "Trying again…")
                    try? await Task.sleep(for: .seconds(3))
                    if token == rivalLoad && replaying && holeIndex == n { loadRivals() }
                    return
                }
                setRivals(list, c)
                replayLoaded = true
                return
            }
            guard !list.isEmpty else { return }
            setRivals(list, c)
        }
    }

    private func myID(_ c: Challenge) -> String { c.everyone.first(where: \.me)?.id ?? "me" }
    private func name(of id: String, _ c: Challenge) -> String {
        let n = c.everyone.first { $0.id == id }?.name ?? "Someone"
        return String(n.split(separator: " ").first ?? Substring(n))
    }

    /// Tee order for this hole, from everyone's scores so far (your own from this phone, the freshest).
    private func honorsOrder(_ c0: Challenge) -> [String] {
        let c = Challenges.shared.challenge(c0.id) ?? c0
        let players = c.everyone.filter { !$0.declined }.map { p -> (id: String, cards: [Int?]) in
            (p.id, p.me ? cards.map { Optional($0) } : p.cards)
        }
        return Rival.honors(players, hole: holeIndex)
    }

    private func setRivals(_ list: [Challenges.HoleShots], _ c: Challenge) {
        let order = honorsOrder(c), me = order.firstIndex(of: myID(c)) ?? 0
        let ranked = list.sorted { (order.firstIndex(of: $0.id) ?? 99) < (order.firstIndex(of: $1.id) ?? 99) }
        rivals = ranked.enumerated().compactMap { i, h in
            let shots = h.shots.compactMap(ShotInput.init(array:))
            guard !shots.isEmpty else { return nil }
            let isMe = h.id == myID(c)
            return Rival(id: h.id, name: isMe ? "You" : h.name, color: isMe ? "#ffffff" : Rival.colors[i % Rival.colors.count], shots: shots,
                         strokes: h.strokes, first: (order.firstIndex(of: h.id) ?? 99) < me, hole: hole)
        }
        if replaying {
            // Everyone takes turns: first shots in honors order, then second shots, and so on.
            for k in 0..<(rivals.map(\.shots.count).max() ?? 0) {
                for i in rivals.indices where k < rivals[i].shots.count { watchQueue.append(i) }
            }
            watchDelay = 0.5
            return
        }
        // Coming back to a hole part-way through: their balls go straight to where they'd be by now.
        if !shots.isEmpty || phase != .aiming {
            for i in rivals.indices { while rivals[i].hit < rivalTarget(i) { rivals[i].playInstantly() } }
        }
        queueRivals()
    }

    /// How many of a friend's shots should have been shown by now: one for each of yours (one more if
    /// they have the honors), and all of them once you've holed out.
    private func rivalTarget(_ i: Int) -> Int {
        let r = rivals[i]
        let n = play.finished ? r.shots.count : (r.first ? shots.count + 1 : shots.count)
        return min(n, r.shots.count)
    }

    private func queueRivals() {
        if replaying { return }
        for i in rivals.indices {
            let queued = watchQueue.filter { $0 == i }.count
            for _ in 0..<max(0, rivalTarget(i) - rivals[i].hit - queued) { watchQueue.append(i) }
        }
        if !watchQueue.isEmpty && watchingIndex == nil { watchDelay = max(watchDelay, 0.5) }
    }

    /// A friend's shot (or, in a replay, anyone's) has come to rest.
    private func endWatch(_ w: Int) {
        rivalAcc = 0
        watchingIndex = nil
        watching = nil
        watchDelay = 0.5
        let r = rivals[w]
        if r.holed || r.play.finished {
            let n = r.play.strokes
            showToast("\(r.shortName): \(n)", n == 1 ? "Hole in one!" : Game.scoreName(n - hole.par))
            if play.finished || (replaying && watchQueue.isEmpty) { rivalHold = 1.5 }
        }
    }

    private func tickRivals(_ dt: Double) {
        if let w = watchingIndex {
            // Friends' shots play a bit faster than real time, so watching them costs little.
            rivalAcc += dt * 1.6
            let steps = Int(rivalAcc / Physics.dt)
            rivalAcc -= Double(steps) * Physics.dt
            if rivals[w].advance(steps: min(steps, 40)) { endWatch(w) }
            return
        }
        if rivalHold > 0 { rivalHold -= dt }
        // Waits while you pull back a swing; a finger just resting (or left over from a tap) doesn't count.
        guard !watchQueue.isEmpty, drag?.moved != true, introT <= 0, !overview,
              phase == .aiming || (phase == .holing && holedT <= 0) else { return }
        watchDelay -= dt
        guard watchDelay <= 0 else { return }
        let i = watchQueue.removeFirst()
        guard rivals[i].hit < rivals[i].shots.count else { return }
        drag = nil
        power = 0
        rivals[i].strike()
        rivalAcc = 0
        watchingIndex = i
        lastWatched = i
        watching = rivals[i].shortName
    }

    #if DEBUG
    /// A simple bot's shots for a hole (aims at the cup, `k` scales how far it tries to hit).
    static func botShots(_ hole: Hole, _ k: Double) -> [[Double]] {
        var p = HolePlay(hole: hole), out: [[Double]] = []
        while !p.finished && out.count < 10 {
            let b = p.ball, club = Shots.suggestedClub(hole, b), yaw = Shots.suggestedYaw(hole, b)
            let d = hypot(hole.cup.x - b.position.x, hole.cup.z - b.position.z)
            let want = (club == .putter ? d * 1.08 : d * 0.92) * k
            var lo = 0.05, hi = 1.0
            for _ in 0..<20 {
                let m = (lo + hi) / 2
                if Double(Shots.estimate(hole, b, club: club, power: m).yards) < want { lo = m } else { hi = m }
            }
            let power = min(1, hi)
            p.play(club: club, power: power, yaw: yaw)
            out.append([Double(club.rawValue), power, yaw])
        }
        return out
    }
    #endif

    /// A tap while friends' shots are shown: jump them all to where they end up.
    private func skipRivals() {
        if let w = watchingIndex { while !rivals[w].advance(steps: 2000) {} }
        for i in watchQueue where rivals[i].hit < rivals[i].shots.count { rivals[i].playInstantly() }
        watchQueue = []
        watchingIndex = nil
        watching = nil
        watchDelay = 0
        rivalHold = 0
    }

    // MARK: input

    func selectClub(_ c: ClubChoice) {
        guard phase == .aiming else { return }
        if tutorial && coachDone.contains(.aim) && c != .putter { coachDone.insert(.club) }
        choice = c
    }

    func toggleOverview() {
        overview.toggle()
        introT = 0
    }

    func touchBegan(_ p: CGPoint) {
        if phase == .flying { flick = p; return }
        if replaying {
            if overview || introT > 0 { overview = false; introT = 0; inIntro = false }
            else if let w = watchingIndex { while !rivals[w].advance(steps: 2000) {}; endWatch(w) }
            return
        }
        // A tap while a friend's shot is shown (or about to be) skips to where their balls end up.
        if watchingIndex != nil || (!watchQueue.isEmpty && introT <= 0 && !overview) { skipRivals(); return }
        // play.finished is set while the 10-stroke pick-up toast shows; a swing then would trap in HolePlay.strike.
        guard phase == .aiming, drag == nil, !play.finished else { return }
        if overview || introT > 0 {
            overview = false
            introT = 0
            inIntro = false
            return
        }
        drag = Drag(start: p, current: p, yaw0: aimYaw)
        dismissHint()
        updateAim()
    }

    func touchMoved(_ p: CGPoint) {
        if let f = flick {
            let dy = Double(p.y - f.y)
            if abs(dy) > 40 { flick = nil; swipeSpin(dy > 0 ? 1 : -1) }
            return
        }
        guard var d = drag else { return }
        d.current = p
        if !d.moved {
            let dx = p.x - d.start.x, dy = p.y - d.start.y
            if hypot(dx, dy) > 14 {
                d.moved = true
                if abs(dx) > abs(dy) * 1.4 { d.turning = true }
            }
        }
        drag = d
        if d.turning {
            aimYaw = d.yaw0 - Double(p.x - d.start.x) * 0.005
        } else {
            let a = aimCalc()
            if a.power > 0 { aimYaw = d.yaw0 - a.offset }
        }
        updateAim()
    }

    func touchEnded(cancelled: Bool = false) {
        flick = nil
        guard drag != nil else { return }
        let a = aimCalc()
        drag = nil
        power = 0
        cancelArmed = false
        if !cancelled && a.power > 0 { shoot(a.power) }
    }

    /// A swipe while the ball flies: down = backspin (stops sooner, can pull back), up = topspin (runs on).
    /// One per shot; full strength on the way up, half on the way down, nothing once it lands.
    /// The swipe is saved with the shot so the leaderboard's replay gives the same result.
    private func swipeSpin(_ dir: Int) {
        guard canSwipe else { return }
        swipedThisShot = true
        let k = play.swipe(dir: dir)
        guard k > 0, let s = play.shotSwipe, !shots.isEmpty else { return }
        shots[shots.count - 1] += [Double(s.dir), Double(s.step)]
        saveDaily()
        Haptics.spin(full: k >= 1)
        pop(dir > 0 ? (k >= 1 ? "BACKSPIN!" : "Backspin") : (k >= 1 ? "TOPSPIN!" : "Topspin"), dir > 0 ? "#3a86ff" : "#ff7a00")
        if showSpinHint { showSpinHint = false; UserDefaults.standard.set(true, forKey: "dd.spinHinted") }
        if tutorial { coachDone.insert(.spin) }
    }

    private func dismissHint() {
        if showHint {
            showHint = false
            UserDefaults.standard.set(true, forKey: "dd.hinted")
        }
    }

    /// Same mapping as the web game: pull down for power, sideways to aim.
    private func aimCalc() -> (power: Double, offset: Double) {
        guard let d = drag, !d.turning else { return (0, 0) }
        let px = Double(d.current.x - d.start.x), py = Double(d.current.y - d.start.y)
        let len = hypot(px, py)
        let maxD = min(250, Double(min(screenSize.width, screenSize.height)) * 0.48)
        // A wide dead zone near where the finger went down, so easing back cancels instead of a 0-yard dribble.
        let dead = 36.0
        if len < dead || py < -10 { return (0, 0) }
        let p = min((len - dead) / maxD, 1)
        // Once you've really pulled back, the bottom sliver of power is a cancel zone too.
        if d.pulled && p < 0.05 { return (0, 0) }
        return (p, atan2(-px, max(py, 1)) * 0.5)
    }

    /// A putt at the current aim, simulated with the same physics as the shot: the dashed line the
    /// 3D view draws (`path`, up to where the ball stops or drops) and the yards the HUD shows (`yards`,
    /// rolling on over the cup). One run serves both, cached until the pull, the aim or the ball changes.
    struct PuttPreview {
        var path: [Vec3]
        var yards: Int
    }
    private struct PuttKey: Equatable {
        var power, yaw: Double
        var ball: Vec3
        var generation, strokes: Int
    }
    @ObservationIgnored private var puttCache: (key: PuttKey, preview: PuttPreview)?

    func puttPreview(power: Double) -> PuttPreview {
        let key = PuttKey(power: power, yaw: aimYaw, ball: play.ball.position, generation: playGeneration, strokes: play.strokes)
        if let c = puttCache, c.key == key { return c.preview }
        let H = play.hole
        var b = play.ball
        let start = b.position
        Shots.strike(H, &b, club: .putter, power: power, yaw: aimYaw)
        var path = [b.position], pathDone = false
        for i in 0..<(240 * 12) {
            let r = Physics.step(H, &b)
            // The line ends where the ball first stops, drops or goes in the water.
            if !pathDone {
                if r != nil { pathDone = true; path.append(b.position) } else if i % 12 == 0 { path.append(b.position) }
            }
            // The yards roll on over the cup: stopping there would hold the yards at the pin, then leap once the putt is too firm to drop.
            if let r, r != .holed { break }
        }
        if !pathDone { path.append(b.position) }
        let p = PuttPreview(path: path, yards: Int(hypot(b.position.x - start.x, b.position.z - start.z).rounded()))
        puttCache = (key, p)
        return p
    }

    private func updateAim() {
        let a = aimCalc()
        if a.power > 0.12, var d = drag, !d.pulled { d.pulled = true; drag = d }
        let armed = (drag?.pulled ?? false) && a.power == 0 && drag?.turning == false
        if armed != cancelArmed { cancelArmed = armed; if armed { Haptics.powerNotch(full: false) } }
        // A light tick every tenth of power while pulling back, a firmer one at full.
        let notch = Int(a.power * 10), oldNotch = Int(power * 10)
        if notch != oldNotch && a.power > 0 { Haptics.powerNotch(full: notch >= 10) }
        power = a.power
        if a.power > 0 {
            let e = Shots.estimate(hole, ball, club: club, power: a.power)
            // Putts: run the real roll (slope, fringe and all), so the yards shown are where it actually stops.
            powerYards = club == .putter ? puttPreview(power: a.power).yards : e.yards
            powerIsRoll = e.isRoll
            let v = Shots.launchVelocity(hole, ball, club: club, power: a.power, yaw: 0)
            powerApex = e.isRoll ? 0 : Int((v.y * v.y / (2 * hole.gravity)).rounded())
        } else {
            powerYards = 0
        }
    }

    private func shoot(_ p: Double) {
        guard !play.finished else { return }
        if tutorial {
            if let tip = coachTip { coachDone.insert(tip) }
            coachDone.insert(.aim)
            if club != .putter && hole.spinRules { spinTipShots += 1 }
        }
        lastSwing = club
        shotStart = play.ball.position
        play.strike(club: club, power: p, yaw: aimYaw)
        shots.append([Double(club.rawValue), min(max(p, 0), 1), aimYaw])
        saveDaily()
        Haptics.strike(power: p, putt: club == .putter)
        if let sand = hole.theme.bunker, play.ball.lie == sand, club != .putter {
            puff = Puff(x: play.ball.position.x, z: play.ball.position.z, kind: .sand, t0: time)
        }
        if club != .putter {
            pop(p > 0.9 && club == .driver ? Quips.bigDrive : p > 0.6 ? Quips.solid : Quips.soft)
        } else {
            puttsThisHole += 1
        }
        shotStartToCup = hypot(play.ball.position.x - hole.cup.x, play.ball.position.z - hole.cup.z)
        closestToCup = 1e9
        urgedThisShot = false
        bonkedThisShot = false
        Sound.play(club == .putter ? .putt : .drive, volume: club == .putter ? 0.5 + 0.4 * p : 0.55 + 0.45 * p)
        landed = club == .putter
        swipedThisShot = false
        flick = nil
        trail = []
        tAcc = 0
        phase = .flying
    }

    // MARK: frame update

    /// Advance the game by one rendered frame.
    func tick(_ rawDt: Double) {
        // Nothing moves behind the launch picture or the menu, so the hole intro and friends' shots aren't missed.
        if onHold { return }
        // Practice hole: the flight slows right down while the coach explains spin.
        let dt = min(0.05, rawDt) * (coachTip == .spin ? 0.35 : 1)
        time += dt
        if toast != nil {
            toastT -= dt
            if comic != nil { comicT -= dt; if comicT <= 0 { comic = nil } }
            if toastT <= 0 { toast = nil }
        }
        if introT > 0 { introT -= dt }
        if inIntro && introT <= 0 { inIntro = false }

        if autoplay { autoStep(dt) }
        tickRivals(dt)
        if replaying && replayLoaded && phase == .aiming && !rivalsBusy {
            replayLoaded = false
            finishHole(rivals.first { $0.name == "You" }?.play.strokes ?? 0)
        }

        switch phase {
        case .flying:
            // After a splash or going out of bounds, hold the view for a moment before the drop.
            if let held = heldOutcome {
                heldT -= dt
                if heldT <= 0 { heldOutcome = nil; shotEnded(held) }
                break
            }
            tAcc += dt
            let wasAir = play.ball.airborne
            let pinHitsBefore = play.ball.pinHits
            let bonksBefore = play.ball.bonks
            let h = Physics.dt
            var n = 0
            var outcome: ShotOutcome?
            while tAcc >= h && outcome == nil && n < 40 {
                outcome = play.advance(steps: 1)
                tAcc -= h
                n += 1
            }
            ballDraw = play.ball.position
            if !play.ball.airborne {
                closestToCup = min(closestToCup, hypot(play.ball.position.x - hole.cup.x, play.ball.position.z - hole.cup.z))
            }
            if play.ball.pinHits > pinHitsBefore {
                Haptics.strike(power: 0.7, putt: false)
                Sound.play(.pin)
                pinWobble = 1
                pop(Quips.pin)
                earn(.flagHit)
                badges.save()
            }
            if play.ball.bonks > bonksBefore && !bonkedThisShot {
                bonkedThisShot = true
                pop(Quips.bonk)
            }
            // A longer putt still rolling right at the cup: cheer it on.
            if lastSwing == .putter && !urgedThisShot && shotStartToCup >= 4 && !play.ball.airborne {
                let d = hypot(play.ball.position.x - hole.cup.x, play.ball.position.z - hole.cup.z)
                if d < 1.6 && d > 0.3 && hypot(play.ball.velocity.x, play.ball.velocity.z) > 0.4 {
                    urgedThisShot = true
                    pop(Quips.rolling)
                }
            }
            if wasAir && !play.ball.airborne && !landed {
                landed = true
                if let sand = hole.theme.bunker, play.ball.lie == sand {
                    puff = Puff(x: play.ball.position.x, z: play.ball.position.z, kind: .sand, t0: time)
                }
                Haptics.land()
                Sound.play(.land, volume: 0.6)
            }
            if let outcome, outcome == .water || outcome == .lava || outcome == .out {
                tAcc = 0
                let p = play.ball.position
                switch outcome {
                case .water: puff = Puff(x: p.x, z: p.z, kind: .water, t0: time); pop(Quips.water); ballVisible = false
                case .lava: puff = Puff(x: p.x, z: p.z, kind: .lava, t0: time); pop(Quips.lava); ballVisible = false
                default: pop(Quips.out)
                }
                heldOutcome = outcome
                heldT = 1.4
            } else if let outcome {
                tAcc = 0
                shotEnded(outcome)
            } else if play.ball.airborne || trail.count < 400 {
                trail.append(play.ball.position)
            }
        case .aiming:
            if pendingAim > 0 {
                pendingAim -= dt
                if pendingAim <= 0 { aimYaw = Shots.suggestedYaw(hole, ball) }
            }
            if pickUpT > 0 {
                pickUpT -= dt
                if pickUpT <= 0 {
                    if rivalsBusy { pickUpT = 0.01 } else { finishHole(HolePlay.maxStrokes) }
                }
            }
        case .holing:
            holedT -= dt
            if var A = holeAnim {
                A.t += dt
                let k = min(A.t / 0.2, 1), e = k * (2 - k)
                let cup = hole.cup
                let x = A.x0 + (cup.x - A.x0) * e, z = A.z0 + (cup.z - A.z0) * e
                // Terrain greens have a real cup to drop into; raised (block) greens only a flat disc.
                let deep = hole.theme.kind == .terrain
                let fall = max(0, A.t - 0.08), bottom = deep ? cup.y - 0.45 : cup.y - 0.05
                var y = A.y0 - 9 * fall * fall
                if y < bottom {
                    let tb = A.t - 0.08 - ((A.y0 - bottom) / 9).squareRoot()
                    y = bottom + abs(sin(tb * 22)) * 0.25 * exp(-tb * 9)
                }
                ballDraw = Vec3(x, y, z)
                holeAnim = A
            }
            if holedT <= 0 && !rivalsBusy {
                holeAnim = nil
                finishHole(play.strokes)
            }
        case .holeCard, .finished:
            break
        }
    }

    private func autoStep(_ dt: Double) {
        switch phase {
        case .aiming where !inIntro && introT <= 0 && drag == nil && pickUpT <= 0:
            autoT += dt
            guard autoT > 1.6 else { return }
            autoT = 0
            choice = ClubChoice(Shots.suggestedClub(hole, ball))
            aimYaw = Shots.suggestedYaw(hole, ball)
            let d = hypot(hole.cup.x - ball.position.x, hole.cup.z - ball.position.z)
            let want = club == .putter ? d * 1.08 : d * 0.92
            var lo = 0.05, hi = 1.0
            for _ in 0..<24 {
                let m = (lo + hi) / 2
                if Double(Shots.estimate(hole, ball, club: club, power: m).yards) < want { lo = m } else { hi = m }
            }
            shoot(min(1, hi))
        case .holeCard where !tutorial:
            autoT += dt
            if autoT > 2.5 { autoT = 0; nextHole() }
        case .finished:
            autoT += dt
            if autoT > 3.5 {
                autoT = 0
                let ids = Themes.all.map(\.id)
                let i = ids.firstIndex(of: course.theme.id) ?? -1
                playWorld(ids[(i + 1) % ids.count])
            }
        default:
            autoT = 0
        }
    }

    private func shotEnded(_ outcome: ShotOutcome) {
        ballVisible = true
        let ev = play.finish(outcome, trail: trail)
        ballDraw = play.ball.position
        if ev.penalty {
            Haptics.penalty()
            showToast("+1 stroke 😅", "Drop and play on")
        }
        if ev.outcome == .holed {
            let n = play.strokes
            showToast(n == 1 ? "Hole in one! 🏆" : Game.scoreName(n - hole.par) + Game.scoreEmoji(n - hole.par), "\(n) \(n == 1 ? "stroke" : "strokes")")
            let d = n - hole.par
            if n == 1 { celebrate(.ace) }
            else if d <= -2 { celebrate(.eagle) }
            else if d == -1 { celebrate(.birdie) }
            else if !ev.tapIn && lastSwing != .putter && shotLength >= 15 { celebrate(.great) }   // chip-in
            if lastSwing != .putter && !ev.tapIn && n > 1 { earn(.chipIn) }
            if lastSwing == .putter && shotStartToCup >= 10 { earn(.longPutt) }
            badges.save()
            if n == 1 { pop(Quips.ace) }
            else if lastSwing != .putter && !ev.tapIn { pop(Quips.chipIn) }
            else if puttsThisHole >= 3 { pop(Quips.threePutt) }
            phase = .holing
            holedT = 1.6
            queueRivals()
            let p = play.ball.position
            holeAnim = (p.x, p.z, max(p.y, hole.cup.y + Ball.radius), 0)
            Haptics.holed()
            Sound.play(.cup)
            holedClock = time
            return
        }
        phase = .aiming
        queueRivals()
        if ev.pickedUp {
            showToast("Pick up 🛑", "10 is the max")
            pop(Quips.pickUp)
            pickUpT = 0.9
            return
        }
        if outcome == .rest {
            if !ev.penalty && lastSwing != .putter && ev.yards >= 40 && ev.yardsToPin <= 3, !autoplay {
                earn(.dart)
                badges.save()
            }
            if !ev.penalty && lastSwing != .putter && ev.yards >= 40 && ev.yardsToPin <= 8 {
                showToast("Great shot! ⭐", "\(ev.yards) yds · \(ev.yardsToPin) to the pin")
                celebrate(.great)
                pop(Quips.nearPin)
            } else if !ev.penalty {
                // Routine shots get no pop-up; the cheeky ones only for something worth teasing.
                if lastSwing == .putter && closestToCup < 1.9 { pop(Quips.lipOut) }
                else if lastSwing == .putter && shotStartToCup < 4 { pop(Quips.shortMiss) }
                else if lastSwing != .putter && ev.yards < 15 { pop(Quips.weak) }
                else if let sand = hole.theme.bunker, sand != hole.theme.rough, play.ball.lie == sand, lastSwing != .putter { pop(sand == .sand ? Quips.bunker : sand == .snow ? Quips.snow : Quips.dust) }
                else if leftLongPutt(ev) { pop(Quips.longLeft) }
                else if play.strokes == 1 && hole.par >= 4 && lastSwing != .putter && play.ball.lie == hole.theme.fair
                            && hole.theme.fair != hole.theme.rough && hole.theme.fair != hole.theme.green { pop(Quips.fairway) }
            }
        }
        pendingAim = 0.5
        choice = ClubChoice(Shots.suggestedClub(hole, ball))
    }

    /// A putt that stopped well short (or long) of a long one, or a chip onto the green that still leaves a long putt.
    private func leftLongPutt(_ ev: HolePlay.ShotEvent) -> Bool {
        let left = Double(ev.yardsToPin)
        if lastSwing == .putter { return shotStartToCup >= 8 && left >= max(6, shotStartToCup * 0.4) }
        return hole.theme.green != hole.theme.fair && play.ball.lie == hole.theme.green && left >= 12
    }

    /// Holes in a row, ending with the last one played, finished under par (for the hole card's streak lines).
    var underParStreak: Int {
        var n = 0
        for (score, par) in zip(cards, course.pars).reversed() {
            if score < par { n += 1 } else { break }
        }
        return n
    }

    /// Counts a badge (not in autoplay). The first time, it's shown on the hole card.
    /// `again: false` for milestone badges that shouldn't add to their count every time.
    private func earn(_ b: Badge, again: Bool = true) {
        guard !autoplay, !tutorial else { return }
        if !again && badges.has(b) { return }
        if badges.earn(b, on: CourseDate.today()), !newBadges.contains(b) { newBadges.append(b) }
    }

    private func celebrate(_ kind: Celebration.Kind) {
        celebration = Celebration(kind: kind)
        Haptics.celebrate(big: kind != .great)
    }

    private func showToast(_ a: String, _ b: String) {
        toast = Toast(title: a, subtitle: b)
        toastT = 1.7
    }

    // MARK: aim helpers for the 3D view

    /// Current pull, for drawing the predicted arc (0 when not pulling).
    var aimPower: Double { aimCalc().power }

    // MARK: scoring text

    var toParText: String { Game.fmtPar(cards.reduce(0, +) - course.pars.prefix(cards.count).reduce(0, +)) }

    static func fmtPar(_ d: Int) -> String { d == 0 ? "E" : (d > 0 ? "+\(d)" : "\(d)") }

    static func scoreName(_ d: Int) -> String {
        switch d {
        case ...(-3): return "Albatross!"
        case -2: return "Eagle!"
        case -1: return "Birdie!"
        case 0: return "Par"
        case 1: return "Bogey"
        case 2: return "Double bogey"
        default: return "+\(d)"
        }
    }

    /// A little picture after a good score's name in the banner ("Birdie! 🐦").
    static func scoreEmoji(_ d: Int) -> String { d <= -2 ? " 🦅" : d == -1 ? " 🐦" : "" }

    static func mph(_ w: Double) -> Int { max(1, Int((w * 3.6).rounded())) }

    /// Wind arrow angle in degrees relative to where the player is aiming (0 = helping, straight ahead).
    var windAngle: Double {
        let fx = sin(aimYaw), fz = cos(aimYaw), rx = -cos(aimYaw), rz = sin(aimYaw)
        let a = atan2(hole.wind.x * rx + hole.wind.z * rz, hole.wind.x * fx + hole.wind.z * fz) * 180 / .pi
        return (a / 5).rounded() * 5
    }

    var windSpeed: Double { hypot(hole.wind.x, hole.wind.z) }
}

/// The three club buttons.
enum ClubChoice: CaseIterable, Hashable {
    case driver, iron, putter

    init(_ c: Club) {
        switch c {
        case .driver: self = .driver
        case .iron, .wedge: self = .iron
        case .putter: self = .putter
        }
    }

    var name: String {
        switch self {
        case .driver: return "Driver"
        case .iron: return "Iron"
        case .putter: return "Putter"
        }
    }

    /// The DivotCore club this button swings from here. Inside 90 yards of the pin, or from a
    /// bunker, the iron uses the high wedge flight, the same split the game's own club suggestion uses.
    func club(_ H: Hole, _ ball: Ball) -> Club {
        switch self {
        case .driver: return .driver
        case .putter: return .putter
        case .iron:
            if Shots.inBunker(H, ball) { return .wedge }
            let d = hypot(H.cup.x - ball.position.x, H.cup.z - ball.position.z)
            return d <= 90 ? .wedge : .iron
        }
    }
}

struct Comic: Equatable {
    var word: String
    var color: String
    var tilt: Double
    var id = UUID()
}

struct Celebration: Equatable {
    enum Kind { case great, birdie, eagle, ace }
    var kind: Kind
    var id = UUID()
}

/// Ball looks the player can pick in the menu. Cosmetic only: physics never changes.
enum BallStyle: String, CaseIterable, Identifiable {
    case classic, sunshine, flamingo, midnight, mint, lava

    var id: String { rawValue }

    var name: String {
        switch self {
        case .classic: return "Classic"
        case .sunshine: return "Sunshine"
        case .flamingo: return "Flamingo"
        case .midnight: return "Midnight"
        case .mint: return "Mint"
        case .lava: return "Lava"
        }
    }

    /// Body colour, and an alignment line for the few balls that have one.
    var colors: (body: String, stripe: String?) {
        switch self {
        case .classic: return ("#ffffff", nil)
        case .sunshine: return ("#ffd23f", nil)
        case .flamingo: return ("#ff8fb8", nil)
        case .midnight: return ("#22163a", "#ffd23f")
        case .mint: return ("#7be0c3", nil)
        case .lava: return ("#ff5a1f", "#3a1a1a")
        }
    }
}
