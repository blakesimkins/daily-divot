import SwiftUI
import DivotCore

struct MenuView: View {
    let game: Game
    @Environment(\.dismiss) private var dismiss
    @State private var check = EngineCheck.Result.idle
    @State private var soundOn = Sound.enabled
    @State private var hapticsOn = Haptics.enabled

    var body: some View {
        NavigationStack {
            List {
                // The main thing: today's course, one big button.
                Section {
                    let resume = game.dailyInProgress
                    Button {
                        if resume { game.resumeDaily() } else { game.playWorld("daily") }
                        dismiss()
                    } label: {
                        VStack(spacing: 2) {
                            Text(resume ? "Resume today's round" : game.dailyDoneToday ? "See today's round" : "Play today's course").font(.system(size: 22, weight: .black, design: .rounded))
                            Text(Themes.forDate(CourseDate.today()).name + (resume ? " · thru \(game.dailyThru)" : ""))
                                .font(.system(size: 14, weight: .heavy, design: .rounded)).opacity(0.75)
                        }
                        .foregroundStyle(Ink.ink)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(Ink.yellow, in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Ink.ink, lineWidth: 3))
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    if game.stats.streak > 0 {
                        StreakBadge(days: game.stats.streak, best: game.stats.bestStreak ?? 0)
                            .frame(maxWidth: .infinity)
                            .listRowBackground(Color.clear)
                    }
                }
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(game.course.theme.name).font(.system(size: 24, weight: .black, design: .rounded))
                        Text(game.course.theme.blurb + " A new nine holes every day.")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                        Text("9 holes · par \(game.totalPar) · thru \(game.cards.count)")
                            .font(.system(size: 14, weight: .heavy, design: .rounded))
                    }
                    .padding(.vertical, 4)
                    // Today's course is one go; other worlds can be started over.
                    if game.worldID != "daily" {
                        Button("Start the round again") { game.newRound(); dismiss() }
                    }
                }
                Section {
                    Toggle("Sound", isOn: Binding(get: { soundOn }, set: { soundOn = $0; Sound.enabled = $0 }))
                    Toggle("Vibration", isOn: Binding(get: { hapticsOn }, set: { hapticsOn = $0; Haptics.enabled = $0 }))
                } footer: {
                    Text("Sounds are quiet and also follow your phone's silent switch.")
                }
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                Section("Worlds") {
                    ForEach(Themes.all, id: \.id) { th in
                        Button { game.playWorld(th.id); dismiss() } label: {
                            worldRow(th.name, th.blurb, on: game.worldID == th.id)
                        }
                    }
                }
                .buttonStyle(.plain)
                Section {
                    NavigationLink {
                        BadgesView(game: game)
                    } label: {
                        HStack(spacing: 12) {
                            BadgeMedal(badge: .ace, earned: true, size: 34)
                            Text("Badges").font(.system(size: 17, weight: .heavy, design: .rounded))
                            Spacer()
                            Text("\(game.badges.earnedCount) of \(Badge.allCases.count)")
                                .font(.system(size: 15, weight: .heavy, design: .rounded)).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Your ball") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                        ForEach(BallStyle.allCases) { style in
                            Button { game.ballStyle = style } label: {
                                VStack(spacing: 6) {
                                    DesignSwatch(design: style.design)
                                        .frame(width: 52, height: 52)
                                        .overlay(Circle().stroke(!game.usingCustom && game.ballStyle == style ? Ink.yellow : .clear, lineWidth: 4).padding(-6))
                                    Text(style.name).font(.system(size: 13, weight: .heavy, design: .rounded))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                        }
                        // The player's own ball.
                        Button { game.useCustomDesign(game.customDesign) } label: {
                            VStack(spacing: 6) {
                                DesignSwatch(design: game.customDesign)
                                    .frame(width: 52, height: 52)
                                    .overlay(Circle().stroke(game.usingCustom ? Ink.yellow : .clear, lineWidth: 4).padding(-6))
                                Text("Yours").font(.system(size: 13, weight: .heavy, design: .rounded))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 6)
                    NavigationLink {
                        BallMakerView(game: game)
                    } label: {
                        Label("Make your own ball", systemImage: "paintbrush.pointed.fill")
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                    }
                }
                Section("Daily reminder") {
                    Toggle("Remind me when the new course is ready", isOn: Bindable(Reminders.shared).enabled)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                    if Reminders.shared.enabled {
                        DatePicker("Time", selection: Bindable(Reminders.shared).time, displayedComponents: .hourAndMinute)
                    }
                    if Reminders.shared.denied {
                        Text("Notifications are off for Dimple. Turn them on in the iPhone's Settings app.")
                            .font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                    }
                }
                Section("Your clubs") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 14) {
                        ForEach(ClubStyle.allCases) { style in
                            let open = style.unlocked(game.stats)
                            Button { if open { game.clubStyle = style; Haptics.tick() } } label: {
                                VStack(spacing: 4) {
                                    HStack(spacing: -4) {
                                        ForEach([ClubChoice.driver, .iron, .putter], id: \.self) { c in
                                            ClubArt(club: c, style: style).frame(width: 34, height: 91)
                                        }
                                    }
                                    .frame(height: 58, alignment: .top).clipped()
                                    .padding(.horizontal, 6)
                                    .opacity(open ? 1 : 0.3)
                                    .overlay { if !open { Image(systemName: "lock.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(Ink.ink) } }
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(game.clubStyle == style ? Ink.yellow : .clear, lineWidth: 4).padding(-4))
                                    Text(style.name).font(.system(size: 13, weight: .heavy, design: .rounded))
                                    if !open {
                                        Text(style.unlockHint).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                                            .multilineTextAlignment(.center).lineLimit(2)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                }
                #if DEBUG
                Section {
                    Button {
                        check = .running
                        Task {
                            let r = await EngineCheck.run()
                            check = r
                        }
                    } label: {
                        Text("Check the physics on this phone")
                    }
                    .disabled(check == .running)
                    switch check {
                    case .idle: EmptyView()
                    case .running: HStack { ProgressView(); Text("Replaying 288 shots…") }
                    case .done(let ok, let total, let first):
                        VStack(alignment: .leading, spacing: 4) {
                            Text(ok == total ? "All \(total) shots match the web game exactly." : "\(ok) of \(total) shots match.")
                                .font(.system(size: 16, weight: .heavy, design: .rounded))
                                .foregroundStyle(ok == total ? .green : .red)
                            if let first { Text("First difference: \(first)").font(.footnote) }
                        }
                    case .failed(let msg): Text(msg).foregroundStyle(.red)
                    }
                } header: {
                    Text("Engine check")
                } footer: {
                    Text("Replays the same test shots as the web game and checks every ball lands in the same spot.")
                }
                #endif

            }
            .navigationTitle("Dimple")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.bold).tint(Ink.ink) } }
        }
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

/// A flat picture of a ball style for the menu.
extension MenuView {
    func worldRow(_ title: String, _ sub: String, on: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .heavy, design: .rounded))
                Text(sub).font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(Ink.ink) }
        }
        .contentShape(Rectangle())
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
