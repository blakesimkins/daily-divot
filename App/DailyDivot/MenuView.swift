import SwiftUI
import DivotCore

/// The clubhouse: one scrolling page with today's course, your numbers, your bag,
/// the worlds and your past rounds. Settings live behind the cog.
struct MenuView: View {
    let game: Game
    @Environment(\.dismiss) private var dismiss
    @State private var showSettings = false
    @State private var showBoard = false
    @State private var showChallenges = false
    /// Test builds: `-bag` opens the bag at launch (for screenshots).
    @State private var showBag = ProcessInfo.processInfo.arguments.contains("-bag")
    @State private var today = Game.makeCourse("daily")
    /// A locked world that was tapped: shows the All Worlds offer, then its round setup once bought.
    @State private var wanted: String?
    /// The world whose round setup (wind, greens, rain) is open. Test builds: `-setup <world>`.
    @State private var setupFor: String? = MenuView.argValue("-setup")

    private func tap(_ id: String) {
        if Store.shared.canPlay(id) { setupFor = id } else { wanted = id }
    }

    static func argValue(_ name: String) -> String? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
        return a[i + 1]
    }
    /// The course whose hole maps are showing (test builds: `-holemap <world>` opens one at launch).
    @State private var mapOf: MapTarget? = {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-holemap"), i + 1 < a.count else { return nil }
        return MapTarget(id: a[i + 1])
    }()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    todayCard.padding(.horizontal, 16).padding(.top, 8)
                    statsRow.padding(.horizontal, 16).padding(.top, 16)

                    SectionHead(title: "Challenges")
                    ChallengesCard { showChallenges = true }
                        .padding(.horizontal, 16)

                    SectionHead(title: "Your bag")
                    NavigationLink { BagView(game: game) } label: { bagCard }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 16)
                        .navigationDestination(isPresented: $showBag) { BagView(game: game) }

                    SectionHead(title: "Courses") { CoursesView(game: game, onPlay: { dismiss() }) }
                    coursesStrip

                    SectionHead(title: "Real courses") { CoursesView(game: game, onPlay: { dismiss() }) }
                    realCoursesStrip

                    SectionHead(title: "Past rounds") { RoundsView(game: game) }
                    PastRoundsList(rounds: Array(game.roundLog.rounds.prefix(3)))
                        .padding(.horizontal, 16)

                    if Leaderboard.shared.enabled {
                        Button { showBoard = true } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "trophy.fill").font(.system(size: 22, weight: .bold))
                                    .foregroundStyle(Color(hex: "#e0a21a"))
                                    .frame(width: 30)
                                Text("Leaderboard").font(.system(size: 18, weight: .heavy, design: .rounded))
                                Spacer()
                                Text("Today and past days")
                                    .font(.system(size: 15, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
                                Image(systemName: "chevron.right").font(.system(size: 15, weight: .black))
                            }
                            .foregroundStyle(Ink.ink)
                            .padding(.horizontal, 14).frame(minHeight: 58)
                            .clay()
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 16).padding(.top, 14)
                    }

                    NavigationLink { BadgesView(game: game) } label: {
                        HStack(spacing: 12) {
                            BadgeMedal(badge: .ace, earned: true, size: 30)
                            Text("Badges").font(.system(size: 18, weight: .heavy, design: .rounded))
                            Spacer()
                            Text("\(game.badges.earnedCount) of \(Badge.allCases.count)")
                                .font(.system(size: 15, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
                            Image(systemName: "chevron.right").font(.system(size: 15, weight: .black))
                        }
                        .foregroundStyle(Ink.ink)
                        .padding(.horizontal, 14).frame(minHeight: 58)
                        .clay()
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 40)
                }
            }
            .background(Ink.cream.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $setupFor) { w in RoundSetupView(game: game, world: w, onPlay: { dismiss() }) }
            .navigationDestination(isPresented: $showChallenges) { ChallengesView(game: game, onPlay: { dismiss() }) }
        }
        .tint(Ink.ink)
        // The clubhouse is drawn in the game's own colours, so it stays light in dark mode.
        .preferredColorScheme(.light)
        .onChange(of: Push.shared.openChallenges, initial: true) { _, open in
            guard open else { return }
            Push.shared.openChallenges = false
            showSettings = false
            showBoard = false
            showChallenges = true
        }
        .sheet(isPresented: $showBoard) { LeaderboardView(date: today.date) }
        .sheet(isPresented: Binding(get: { wanted != nil }, set: { if !$0 { wanted = nil } })) {
            let w = wanted
            AllWorldsView { if let w { Task { try? await Task.sleep(for: .seconds(0.45)); setupFor = w } } }
        }
        .sheet(item: $mapOf) { t in
            HoleMapView(course: t.id == "daily" ? today : Game.makeCourse(t.id), title: MapTarget.title(t.id, today: today))
                .presentationDetents([.large])
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(game: game, onRestart: { dismiss() })
                .presentationDetents([.large])
        }
    }

    // MARK: pieces

    private var header: some View {
        HStack(spacing: 10) {
            Text("Dimple").font(.system(size: 32, weight: .black, design: .rounded))
            Spacer()
            if game.stats.streak > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill").foregroundStyle(Color(hex: "#ff6b2c"))
                    Text(game.stats.streak == 1 ? "1 day" : "\(game.stats.streak) days")
                }
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .padding(.horizontal, 14).frame(height: 40)
                .clay(radius: 20)
                .accessibilityLabel("\(game.stats.streak) day streak")
            }
            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill").font(.system(size: 20, weight: .bold))
                    .frame(width: 44, height: 44)
                    .clay(radius: 22)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .foregroundStyle(Ink.ink)
        .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 6)
    }

    private var todayCard: some View {
        let theme = today.theme
        let resume = game.dailyInProgress
        // One go a day: once today's nine is in, the button only shows the finished card.
        let doneCards = game.dailyDoneToday && !resume ? Game.dailyCards(today.date) : []
        let done: Int? = doneCards.isEmpty ? nil : doneCards.reduce(0, +)
        return VStack(alignment: .leading, spacing: 0) {
            CourseArt(theme: theme)
                .frame(height: 160)
                .overlay(alignment: .topLeading) { Chip(text: "Today · " + Self.dayLabel(today.date)) .padding(12) }
                .overlay(alignment: .topTrailing) { Chip(text: Self.newCourseIn(), fill: Ink.yellow).padding(12) }
                .overlay(alignment: .bottom) { Rectangle().fill(Ink.ink).frame(height: 3) }
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 10) {
                        Text(theme.name).font(.system(size: 24, weight: .black, design: .rounded)).foregroundStyle(Ink.ink)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        let level = Themes.difficulty(theme.id)
                        Chip(text: level, fill: Color(hex: level == "Easy" ? "#7ee08a" : level == "Hard" ? "#ff9a52" : "#ffd23f"))
                    }
                    Group {
                        if done != nil {
                            Text("9 holes · par \(today.totalPar) · new course tomorrow")
                        } else {
                            Text("9 holes · par \(today.totalPar)" + (resume ? " · thru \(game.dailyThru)" : ""))
                        }
                    }
                    .font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                }
                if let done {
                    Button {
                        game.playWorld("daily")
                        dismiss()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                            Text("See today's round · \(done) (\(RoundLog.toParText(done - today.totalPar)))")
                        }
                        .font(.system(size: 19, weight: .black, design: .rounded))
                        .foregroundStyle(Ink.ink)
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .clay(Color(hex: "#e3f5df"), radius: 18)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        if resume { game.resumeDaily() } else { game.playWorld("daily") }
                        dismiss()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "play.fill")
                            Text(resume ? "Resume · thru \(game.dailyThru)" : "Play today's course")
                        }
                        .font(.system(size: 21, weight: .black, design: .rounded))
                        .foregroundStyle(Ink.ink)
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .clay(Ink.yellow, radius: 18)
                    }
                    .buttonStyle(.plain)
                }
                Button { mapOf = MapTarget(id: "daily") } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "map.fill")
                        Text("See all 9 holes")
                    }
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundStyle(Ink.ink)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .clay(radius: 16)
                }
                .buttonStyle(.plain)
                StandingLine(date: today.date, counted: true)
            }
            .padding(16)
        }
        .clay()
    }

    private var statsRow: some View {
        let best = game.roundLog.best()
        return HStack(spacing: 8) {
            StatTile(label: "Best", value: best.map { RoundLog.toParText($0.toPar) } ?? "–",
                     sub: best.map { Themes.byID($0.theme)?.name ?? "" }, good: (best?.toPar ?? 0) < 0)
            StatTile(label: "Streak", value: "\(game.stats.streak)", sub: "best \(max(game.stats.bestStreak ?? 0, game.stats.streak))")
            StatTile(label: "Rounds", value: "\(game.stats.rounds)", sub: "\(game.stats.holes) \(game.stats.holes == 1 ? "hole" : "holes")")
            NavigationLink { BadgesView(game: game) } label: {
                StatTile(label: "Badges", value: "\(game.badges.earnedCount)", sub: "of \(Badge.allCases.count)")
            }
            .buttonStyle(.plain)
        }
    }

    private var bagCard: some View {
        HStack(spacing: 14) {
            BagArt(clubStyle: game.clubStyle, ball: game.ballDesign).frame(width: 74, height: 104)
                .overlay(alignment: .bottomTrailing) { GolferFace(id: game.golfer, size: 44).offset(x: 12, y: 6) }
            VStack(alignment: .leading, spacing: 6) {
                Text((Golfer.find(game.golfer)?.name ?? "Your golfer") + " · \(game.clubStyle.name) clubs").font(.system(size: 18, weight: .black, design: .rounded))
                    .lineLimit(2).minimumScaleFactor(0.8)
                Text((game.usingCustom ? "Your own ball" : "\(game.ballStyle.name) ball") + lockedText)
                    .font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    ForEach(BallStyle.allCases.prefix(5)) { b in
                        DesignSwatch(design: b.design).frame(width: 24, height: 24)
                            .overlay(Circle().stroke(Ink.ink, lineWidth: 2))
                    }
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 16, weight: .black))
        }
        .foregroundStyle(Ink.ink)
        .padding(12)
        .clay()
    }

    private var lockedText: String {
        let locked = ClubStyle.allCases.filter { !$0.unlocked(game.stats) }.count
        return locked > 0 ? " · \(locked) club set\(locked == 1 ? "" : "s") to unlock" : ""
    }

    private var coursesStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(Themes.all, id: \.id) { th in
                    Button { tap(th.id) } label: {
                        CourseTile(theme: th, best: game.roundLog.best(world: th.id), playing: game.worldID == th.id,
                                   locked: !Store.shared.canPlay(th.id))
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .topTrailing) { MapButton { mapOf = MapTarget(id: th.id) } }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 6).padding(.top, 2)
        }
    }

    private var realCoursesStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(RealCourses.all) { rc in
                    Button { tap(rc.id) } label: {
                        CourseTile(theme: rc.themeValue, best: game.roundLog.best(world: rc.id), playing: RealCourses.baseID(game.worldID) == rc.id, name: rc.name,
                                   locked: !Store.shared.canPlay(rc.id))
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .topTrailing) { MapButton { mapOf = MapTarget(id: rc.id) } }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 6).padding(.top, 2)
        }
    }

    // MARK: dates

    /// "Fri, Dec 18" in the phone's language. Course days are always Gregorian (see `CourseDate`).
    static func dayLabel(_ date: String) -> String {
        guard let d = CourseDate.date(date) else { return date }
        return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// "New in 9h" until local midnight, when the next course arrives.
    static func newCourseIn(_ now: Date = Date()) -> String {
        let cal = Calendar.current
        guard let midnight = cal.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime) else { return "New daily" }
        let mins = Int(midnight.timeIntervalSince(now) / 60)
        return mins >= 60 ? "New in \(mins / 60)h" : "New in \(max(mins, 1))m"
    }
}

/// Replays the golden shots from the web game (Tests/DivotCoreTests/Fixtures/golden.json)
/// on this device, to prove the physics is identical on iPhone.
enum EngineCheck {
    enum Result: Equatable {
        case idle, running
        case done(ok: Int, total: Int, firstMismatch: String?)
        case failed(String)
    }

    private struct Golden: Decodable {
        let courses: [GCourse]
        struct GCourse: Decodable { let date: String; let theme: String; let holes: [GHole] }
        struct GHole: Decodable { let shots: [GShot] }
        struct GShot: Decodable { let club: Int; let p: Double; let yaw: Double; let result: String; let steps: Int; let x: Double; let z: Double; let lie: String }
    }

    static func run() async -> Result {
        await Task.detached(priority: .userInitiated) { () -> Result in
            guard let url = Bundle.main.url(forResource: "golden", withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let golden = try? JSONDecoder().decode(Golden.self, from: data) else {
                return .failed("Couldn't load the test shots.")
            }
            var ok = 0, total = 0
            var first: String?
            for gc in golden.courses {
                let course = Course(date: gc.date)
                for (i, gh) in gc.holes.enumerated() {
                    let h = course.hole(i)
                    for gs in gh.shots {
                        var b = Ball(at: Vec3(h.tee.x, h.tee.y + Ball.radius, h.tee.z))
                        Shots.settle(h, &b)
                        Shots.strike(h, &b, club: Club(rawValue: gs.club)!, power: gs.p, yaw: gs.yaw)
                        var res: ShotOutcome?
                        var n = 0
                        while res == nil && n < 240 * 40 { res = Physics.step(h, &b); n += 1 }
                        total += 1
                        let d = hypot(b.position.x - gs.x, b.position.z - gs.z)
                        if res?.rawValue == gs.result && n == gs.steps && d < 1e-9 && b.lie.rawValue == gs.lie {
                            ok += 1
                        } else if first == nil {
                            first = "\(gc.theme) hole \(i + 1), club \(gs.club): \(n) steps vs \(gs.steps), \(String(format: "%.3g", d)) yds off"
                        }
                    }
                }
            }
            return .done(ok: ok, total: total, firstMismatch: first)
        }.value
    }
}

/// A few soft dimples for the ball swatches in the menu.
struct DimpleDots: View {
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 7
            var row = 0
            var y: CGFloat = step / 2
            while y < size.height {
                var x: CGFloat = row % 2 == 0 ? step / 2 : step
                while x < size.width {
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 1.6, y: y - 1.6, width: 3.2, height: 3.2)), with: .color(.black.opacity(0.13)))
                    x += step
                }
                y += step * 0.87
                row += 1
            }
        }
    }
}
