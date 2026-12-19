import SwiftUI
import DivotCore

/// The on-screen game display: hole and score, wind, clubs, power meter, toasts and score cards.
struct HUDView: View {
    let game: Game
    @Binding var showMenu: Bool
    @State private var showMap = false

    var body: some View {
        ZStack {
            // A grey wash over the course when it's raining (practice conditions).
            if game.conditions.rain {
                Color(hex: "#3a4a5c").opacity(0.2).ignoresSafeArea().allowsHitTesting(false)
            }
            if game.tutorial && game.phase == .holeCard {
                Color(hex: "#22163a").opacity(0.28).ignoresSafeArea()
                TutorialDoneCard(game: game)
                    .padding(16)
                if let c = game.celebration, c.kind != .great {
                    ConfettiView(celebration: c, delay: 0).id(c.id).ignoresSafeArea().allowsHitTesting(false)
                }
            } else if game.phase == .holeCard || game.phase == .finished {
                Color(hex: "#22163a").opacity(0.28).ignoresSafeArea()
                ScoreCardView(game: game, showMenu: $showMenu)
                    .padding(16)
                if let c = game.celebration, c.kind != .great {
                    ConfettiView(celebration: c, delay: 0)
                        .id(c.id)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
            } else {
                playHUD
            }
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: game.toast)
        .sheet(isPresented: $showMap) {
            HoleMapView(course: game.course, title: game.course.real?.name ?? game.course.theme.name, startHole: game.holeIndex,
                        ball: (game.holeIndex, game.ball.position.x, game.ball.position.z))
                .presentationDetents([.large])
        }
        .animation(.easeOut(duration: 0.2), value: game.coachTip)
    }

    private var playHUD: some View {
        ZStack {
            topBar
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .frame(maxHeight: .infinity, alignment: .top)

            // Tap the hole number to see this course's hole maps, with your ball on this one.
            if game.phase == .aiming && !game.isPulling {
                Button { showMap = true } label: {
                    Color.clear.frame(width: 96, height: 76).contentShape(Rectangle())
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "map.fill").font(.system(size: 13, weight: .black)).foregroundStyle(Ink.ink)
                                .frame(width: 26, height: 26).background(Circle().fill(.white)).overlay(Circle().stroke(Ink.ink, lineWidth: 2))
                                .offset(x: -14, y: -16)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("See the hole maps")
                .padding(.leading, 10).padding(.top, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            ClubRack(game: game, showMenu: $showMenu)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .ignoresSafeArea(edges: .bottom)

            if let t = game.toast {
                ToastView(toast: t)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                    .id(t.id)
                    .allowsHitTesting(false)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 200)
            }

            if let c = game.comic {
                // Off to the side, low, so the flight up the middle of the screen stays clear.
                ComicPop(comic: c, golfer: game.golfer)
                    .scaleEffect(0.7)
                    .id(c.id)
                    .allowsHitTesting(false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: c.tilt < 0 ? .bottomLeading : .bottomTrailing)
                    .padding(.horizontal, -20)
                    .padding(.bottom, 300)
            }

            if game.tutorial {
                if let tip = game.coachTip, !game.isPulling {
                    CoachBubble(step: tip)
                        .id(tip)
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                        .allowsHitTesting(false)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 200)
                        .padding(.horizontal, 16)
                }
                Button { Onboarding.shared.skip(game) } label: {
                    Text("Skip practice")
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .pill(radius: 14)
                }
                .buttonStyle(.plain)
                .opacity(game.isPulling ? 0 : 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                // Under the wind box in the top-right corner.
                .padding(.top, 150)
                .padding(.trailing, 10)
            }

            if game.showSpinHint && game.canSwipe && !game.tutorial {
                Text("While it flies: swipe down for backspin, up for topspin")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.center)
                    .padding(12)
                    .pill()
                    .frame(maxWidth: 300)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 220)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            if game.showHint && game.phase == .aiming && !game.inIntro && !game.tutorial && game.watching == nil && !game.rivalsQueued && !game.replaying {
                Text("Put your finger anywhere and pull down to swing. Pull a little left or right to aim. Swipe sideways to turn. Let go to shoot.")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.center)
                    .padding(12)
                    .pill()
                    .frame(maxWidth: 300)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 220)
                    .allowsHitTesting(false)
            }

            if let c = game.celebration {
                ConfettiView(celebration: c)
                    .id(c.id)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            if let w = game.watching {
                VStack(spacing: 2) {
                    Text(w == "You" ? "Your shot" : "\(w)'s shot").font(.system(size: 17, weight: .heavy, design: .rounded))
                    Text("Tap to skip").font(.system(size: 12, weight: .heavy, design: .rounded)).opacity(0.75)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 9)
                .background(Ink.ink.opacity(0.8), in: Capsule())
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 230)
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            if game.cancelArmed {
                Text("Let go to cancel")
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(Ink.ink.opacity(0.8), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 230)
                    .allowsHitTesting(false)
            }
            if game.isPulling {
                PowerMeter(power: game.power, yards: game.powerYards)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, 16)
                    .padding(.bottom, 230)
                    .allowsHitTesting(false)
            }
        }
    }

    /// Hole and yards on the left, score and wind on the right. The middle stays empty: the camera looks
    /// straight down your aim, so the pin and the landing ring always sit in the top middle of the screen.
    private var topBar: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 8) {
                StatBlock(value: game.tutorial ? "1" : "\(game.course.number(game.holeIndex))", caption: "PAR \(game.hole.par)", alignment: .leading)
                yardsPill
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                StatBlock(value: game.toParText, caption: game.replaying ? "REPLAY" : "\(game.strokes) \(game.strokes == 1 ? "SHOT" : "SHOTS")", alignment: .trailing)
                windPill
                // Challenges: who tees off first on this hole (shown on the tee only).
                if let h = game.honors, game.strokes == 0, game.phase == .aiming, game.watching == nil, !game.replaying {
                    Text(h == "You" ? "You have\nthe honors" : "\(h) has\nthe honors")
                        .font(.system(size: 12, weight: .black, design: .rounded))
                        .multilineTextAlignment(.center)
                        .frame(width: 96)
                        .padding(.vertical, 5)
                        .pill(radius: 13)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private var yardsPill: some View {
        VStack(spacing: 0) {
            Text("\(game.yardsToPin)").font(.system(size: 24, weight: .black, design: .rounded))
            Text("YDS TO PIN").font(.system(size: 10, weight: .heavy, design: .rounded))
        }
        .frame(width: 96, height: 48)
        .pill(radius: 16)
        .opacity(game.phase == .aiming && !game.replaying ? 1 : 0)
    }

    private var windPill: some View {
        let mph = Game.mph(game.windSpeed)
        // Calm / breezy / windy at a glance; the stronger it blows, the bigger the arrow and the warmer the pill.
        let strong = game.windSpeed > 0.3 && mph >= 9
        return VStack(spacing: 0) {
            if game.windSpeed > 0.3 {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: mph >= 9 ? 17 : mph >= 5 ? 15 : 12, weight: .black))
                        .rotationEffect(.degrees(game.windAngle))
                    Text("\(mph) MPH")
                }
                Text(mph >= 9 ? "WINDY" : mph >= 5 ? "BREEZY" : "LIGHT")
                    .font(.system(size: 10, weight: .black, design: .rounded))
                    .foregroundStyle(Ink.muted)
            } else {
                Text("NO WIND")
            }
        }
        .font(.system(size: 14, weight: .black, design: .rounded))
        .frame(width: 96, height: 44)
        .background(strong ? Ink.yellow : .clear, in: RoundedRectangle(cornerRadius: 15))
        .pill(radius: 15)
    }

}

/// A big outlined number with a small caption under it (hole number, score).
struct StatBlock: View {
    let value: String
    let caption: String
    let alignment: HorizontalAlignment

    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(value).outlined(size: 46, stroke: 2.5)
            Text(caption).outlined(size: 15, stroke: 1.5)
        }
        .frame(width: 96, alignment: alignment == .leading ? .leading : .trailing)
    }
}

// MARK: pieces

struct ToastView: View {
    let toast: Game.Toast
    var body: some View {
        VStack(spacing: 2) {
            Text(toast.title).outlined(size: 52)
            if !toast.subtitle.isEmpty { Text(toast.subtitle).outlined(size: 20, stroke: 2.5).lineLimit(1).minimumScaleFactor(0.7) }
        }
        .multilineTextAlignment(.center)
    }
}

struct PowerMeter: View {
    let power: Double
    let yards: Int
    private let height: CGFloat = 340
    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            // The distance rides up beside the fill.
            Text("\(yards) yd")
                .outlined(size: 34, stroke: 2.5)
                .fixedSize()
                .offset(y: -height * power + 20)
            ZStack(alignment: .bottom) {
                Capsule().fill(Color.white.opacity(0.9))
                LinearGradient(colors: [Color(hex: "#7fdc7a"), Color(hex: "#f7d84a"), Color(hex: "#f08a3c"), Color(hex: "#e2463a")], startPoint: .bottom, endPoint: .top)
                    .frame(height: height)
                    .mask(alignment: .bottom) { Capsule().frame(height: max(14, height * power)) }
            }
            .frame(width: 14, height: height)
            .overlay(Capsule().stroke(Ink.ink, lineWidth: 2.5))
        }
        .animation(.easeOut(duration: 0.08), value: power)
    }
}

struct RoundButton: View {
    let system: String
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Ink.ink)
                .frame(width: 52, height: 52)
                .background(Circle().fill(on ? Ink.yellow : Color.white.opacity(0.94)).shadow(color: Color(hex: "#1e3c5a").opacity(0.22), radius: 9, x: 0, y: 8))
                .overlay(Circle().stroke(Ink.ink, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }
}

struct ScoreCardView: View {
    let game: Game
    @Binding var showMenu: Bool
    /// Play again on a practice course opens its round setup (wind, greens, rain) first.
    @State private var showSetup = false

    var body: some View {
        let finished = game.phase == .finished
        let n = game.cards.last ?? 0
        let par = game.course.pars[max(0, game.cards.count - 1)]
        let total = game.cards.reduce(0, +)
        VStack(alignment: .leading, spacing: 10) {
            if finished {
                Text("\(game.course.real?.name ?? game.course.theme.name) · \(game.challenge.map { $0.isGroup ? "group challenge" : "challenge vs \($0.them.name)" } ?? (game.holeCounts ? "today's round" : "practice"))").font(.system(size: 14, weight: .black, design: .rounded)).foregroundStyle(Ink.muted)
                Text("Round complete").font(.system(size: 30, weight: .black, design: .rounded))
                HStack(alignment: .lastTextBaseline, spacing: 14) {
                    Text(game.toParText).font(.system(size: 56, weight: .black, design: .rounded))
                    Text("\(total) strokes").font(.system(size: 17, weight: .black, design: .rounded))
                }
                if game.worldID == "daily", game.stats.streak > 0 {
                    StreakBadge(days: game.stats.streak, best: game.stats.bestStreak ?? 0)
                }
            } else {
                Text("Hole \(game.course.number(game.cards.count - 1)) · \(game.cards.count) of \(game.course.pars.count) · par \(par)").font(.system(size: 14, weight: .black, design: .rounded)).foregroundStyle(Ink.muted)
                Text(n == 1 ? "Hole in one!" : n >= HolePlay.maxStrokes ? "Picked up" : Game.scoreName(n - par))
                    .font(.system(size: 30, weight: .black, design: .rounded))
                Text("\(n) \(n == 1 ? "stroke" : "strokes") · total \(game.toParText)").font(.system(size: 16, weight: .black, design: .rounded))
                if n < HolePlay.maxStrokes, let q = Quips.card(n - par, hole: game.cards.count, streak: game.underParStreak) {
                    Text(q).font(.system(size: 15, weight: .heavy, design: .rounded).italic()).foregroundStyle(Ink.muted)
                }
            }
            if let u = game.newlyUnlocked {
                HStack(spacing: 10) {
                    HStack(spacing: -4) {
                        ForEach([ClubChoice.driver, .iron, .putter], id: \.self) { c in
                            ClubArt(club: c, style: u).frame(width: 26, height: 70)
                        }
                    }
                    .frame(height: 42, alignment: .top).clipped()
                    VStack(alignment: .leading, spacing: 1) {
                        Text("New clubs: \(u.name)").font(.system(size: 17, weight: .black, design: .rounded))
                        Text("Now in your bag. Change them in the menu.").font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(Ink.muted)
                    }
                }
            }
            if !game.newBadges.isEmpty {
                NewBadgesRow(badges: game.newBadges)
            }
            ScoreGrid(cards: game.cards, pars: game.course.pars, others: challengeRows,
                      first: game.course.number(0))
            if game.worldID == "daily" {
                StandingLine(date: game.course.date, counted: game.holeCounts)
            }
            if let c = game.challenge {
                ChallengeLine(game: game, id: c.id)
            }
            let oneGo = finished && (game.worldID == "daily" || game.challenge != nil)
            if finished {
                // The round is over: the way out is back to the clubhouse (worlds, bag, past rounds).
                if oneGo {
                    Text(game.challenge != nil ? "Challenge played" : "New course tomorrow")
                        .font(.system(size: 15, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
                        .frame(maxWidth: .infinity)
                }
                HStack(spacing: 10) {
                    if !oneGo {
                        cardButton("Play again", fill: Ink.card) { showSetup = true }
                    }
                    if game.worldID == "daily" && game.cards.count == 9 {
                        // Wordle-style: coloured squares for the nine holes, opens the share sheet.
                        ShareLink(item: ShareText.round(date: game.course.date, course: game.course.real?.name ?? game.course.theme.name,
                                                        cards: game.cards, pars: game.course.pars,
                                                        streak: game.stats.streak, link: Leaderboard.shared.inviteURL)) {
                            cardLabel("Share", icon: "square.and.arrow.up", fill: Ink.yellow)
                        }
                        .buttonStyle(.plain)
                    }
                    cardButton("Main menu", icon: "house.fill", fill: game.worldID == "daily" ? Ink.card : Ink.yellow) { showMenu = true }
                }
            } else {
                cardButton("Hole \(game.course.number(game.cards.count))", fill: Ink.yellow) { game.nextHole() }
            }
        }
        .foregroundStyle(Ink.ink)
        .padding(20)
        .frame(maxWidth: 440)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Ink.ink, lineWidth: 4))
        .background(RoundedRectangle(cornerRadius: 24).fill(Ink.ink).offset(y: 8))
        .sheet(isPresented: $showSetup) {
            NavigationStack {
                RoundSetupView(game: game, world: game.worldID, onPlay: { showSetup = false })
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { showSetup = false } } }
            }
            .tint(Ink.ink)
            .preferredColorScheme(.light)
        }
    }
}

extension ScoreCardView {
    /// During a challenge: the other players' scores, hole by hole, from the server (a row each).
    var challengeRows: [(name: String, cards: [Int?])] {
        guard let id = game.challenge?.id, let c = Challenges.shared.challenge(id) else { return [] }
        guard c.players != nil else { return [(c.them.name, c.other.cards)] }
        // First names only: the name column is narrow, and a group can have up to 6 rows.
        return c.rivals.map { (String($0.name.split(separator: " ").first ?? Substring($0.name)), $0.cards) }
    }

    func cardButton(_ title: String, icon: String? = nil, fill: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) { cardLabel(title, icon: icon, fill: fill) }
            .buttonStyle(.plain)
    }

    func cardLabel(_ title: String, icon: String? = nil, fill: Color) -> some View {
        HStack(spacing: 8) {
            if let icon { Image(systemName: icon).font(.system(size: 20, weight: .bold)) }
            Text(title).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(.system(size: 22, weight: .black, design: .rounded))
        .foregroundStyle(Ink.ink)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(fill, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Ink.ink, lineWidth: 3))
    }
}

struct ScoreGrid: View {
    let cards: [Int]
    let pars: [Int]
    /// Other players on the same holes (a challenge opponent): name and score per hole, nil where not played yet.
    var others: [(name: String, cards: [Int?])] = []
    /// The first hole's number (10 on a back nine).
    var first = 1

    var body: some View {
        let wide = !others.isEmpty
        // 18 holes: the front nine above the back nine.
        VStack(spacing: 6) {
            ForEach(Array(stride(from: 0, to: pars.count, by: 9)), id: \.self) { s in
                nine(Array(s..<min(s + 9, pars.count)), wide: wide)
            }
        }
        .font(.system(size: 14, weight: .black, design: .rounded))
    }

    private func nine(_ idx: [Int], wide: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                cell("#", header: true, width: wide ? 62 : nil)
                ForEach(idx, id: \.self) { cell("\(first + $0)", header: true) }
                if wide { cell("Tot", header: true) }
            }
            HStack(spacing: 0) {
                cell("Par", width: wide ? 62 : nil)
                ForEach(idx, id: \.self) { cell("\(pars[$0])") }
                if wide { cell("\(pars.reduce(0, +))") }
            }
            row("You", cards.map { Optional($0) }, idx, wide: wide)
            ForEach(others.indices, id: \.self) { k in
                row(others[k].name, others[k].cards, idx, wide: wide)
            }
        }
    }

    @ViewBuilder
    private func row(_ name: String, _ cs: [Int?], _ idx: [Int], wide: Bool) -> some View {
        HStack(spacing: 0) {
            cell(name, width: wide ? 62 : nil)
            ForEach(idx, id: \.self) { i in
                if i < cs.count, let n = cs[i] {
                    Text("\(n)")
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .padding(.horizontal, wide ? 2 : 4)
                        .background(Self.color(n, pars[i]), in: RoundedRectangle(cornerRadius: 6))
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 28)
                        .border(Ink.ink, width: 1)
                } else {
                    cell("")
                }
            }
            if wide {
                // Running total against par for the holes played.
                let played = cs.indices.filter { $0 < pars.count && cs[$0] != nil }
                cell(played.isEmpty ? "–" : Game.fmtPar(played.reduce(0) { $0 + cs[$1]! - pars[$1] }))
            }
        }
    }

    private func cell(_ s: String, header: Bool = false, width: CGFloat? = nil) -> some View {
        Text(s)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, width == nil ? 0 : 4)
            .frame(minWidth: width ?? 0, maxWidth: width ?? .infinity, minHeight: 28)
            .background(header ? Color(hex: "#f1e8d6") : .clear)
            .border(Ink.ink, width: 1)
    }

    static func color(_ n: Int, _ p: Int) -> Color {
        let d = n - p
        if n == 1 || d <= -2 { return Color(hex: "#c39bff") }
        if d == -1 { return Color(hex: "#8cc8ff") }
        if d == 0 { return Color(hex: "#a6e59a") }
        if d == 1 { return Color(hex: "#ffc58a") }
        return Color(hex: "#ff9a9a")
    }
}

// MARK: styles

extension View {
    func pill(radius: CGFloat = 14) -> some View {
        self
            .foregroundStyle(Ink.ink)
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(Color.white.opacity(0.94))
                    .shadow(color: Color(hex: "#1e3c5a").opacity(0.22), radius: 9, x: 0, y: 8)
            )
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Ink.ink, lineWidth: 2))
    }
}

extension Text {
    /// Chunky white text with a dark outline, like the web game's headings.
    func outlined(size: CGFloat, stroke: CGFloat = 3) -> some View {
        let base = self.font(.system(size: size, weight: .black, design: .rounded))
        return ZStack {
            ForEach(0..<8, id: \.self) { i in
                let a = Double(i) / 8 * 2 * .pi
                base.foregroundStyle(Ink.ink).offset(x: cos(a) * stroke, y: sin(a) * stroke).accessibilityHidden(true)
            }
            base.foregroundStyle(Ink.ink).offset(y: stroke + 2).accessibilityHidden(true)
            base.foregroundStyle(.white)
        }
        // Fade as one image, so the outline copies don't show through each other.
        .compositingGroup()
    }
}

/// The club picker: real clubs standing in a row, heads up, shafts running off the bottom
/// of the screen. The picked club rises with its distance on a tag (like picking a pencil).
struct ClubRack: View {
    let game: Game
    @Binding var showMenu: Bool

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(hex: "#1e283c").opacity(0.28), .clear], startPoint: .bottom, endPoint: .top)
                .frame(height: 120)
                .allowsHitTesting(false)
            HStack(alignment: .bottom, spacing: 0) {
                RoundButton(system: "house.fill", on: false) { showMenu = true }
                    .padding(.bottom, 30)
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    ForEach(ClubChoice.allCases, id: \.self) { c in
                        ClubPick(choice: c, game: game)
                    }
                }
                .opacity(game.replaying ? 0 : 1)   // nothing to hit while watching a replay
                .allowsHitTesting(!game.replaying)
                Spacer(minLength: 0)
                RoundButton(system: "flag.fill", on: game.overview) { game.toggleOverview() }
                    .padding(.bottom, 30)
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 210, alignment: .bottom)
        .clipped()
        .animation(.spring(response: 0.32, dampingFraction: 0.62), value: game.choice)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: game.phase)
    }
}

struct ClubPick: View {
    let choice: ClubChoice
    let game: Game

    private var distance: String {
        switch choice {
        case .driver: return "180 yds"
        case .iron: return game.club == .wedge ? "75 yds" : "130 yds"
        case .putter: return "roll"
        }
    }

    var body: some View {
        let on = game.choice == choice
        // Tucked away while you pull back, so nothing covers the shot.
        let ready = game.phase == .aiming && !game.isPulling && !game.inIntro
        // Picked: raised. Others: lower. While the ball flies or you swing: all tucked down.
        let drop: CGFloat = !ready ? 130 : (on ? 46 : 88)
        Button {
            if game.choice != choice { Haptics.tick() }
            game.selectClub(choice)
        } label: {
            ZStack(alignment: .top) {
                ClubArt(club: choice, style: game.clubStyle)
                    .frame(width: 86, height: 230)
                    .shadow(color: Color(hex: "#231e3c").opacity(on ? 0.35 : 0.25), radius: on ? 8 : 3, x: 0, y: on ? 6 : 3)
                    .offset(y: drop)
                if on && ready {
                    Text(distance)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Ink.ink)
                        .padding(.horizontal, 9).padding(.vertical, 2)
                        .background(Capsule().fill(Ink.yellow).shadow(color: Ink.ink, radius: 0, x: 0, y: 3))
                        .overlay(Capsule().stroke(Ink.ink, lineWidth: 2))
                        .fixedSize()
                        .offset(x: 6, y: drop + 96)
                        .transition(.opacity)
                }
            }
            .frame(width: 86, height: 210, alignment: .top)
        }
        .buttonStyle(.plain)
        .disabled(!ready)
        .accessibilityLabel(choice.name)
        .accessibilityValue(on ? "Selected, \(distance)" : "")
    }
}


/// A comic-book sound word on a starburst ("WHACK!"): pops in, wobbles, then fades.
struct ComicPop: View {
    let comic: Comic
    /// Your golfer, peeking in from the burst's lower corner (looks only).
    var golfer: String? = nil
    @State private var shown = false
    @State private var gone = false

    var body: some View {
        ZStack {
            Starburst(points: 14)
                .fill(Color(hex: comic.color))
                .overlay(Starburst(points: 14).stroke(Ink.ink, lineWidth: 4))
                .frame(width: 230, height: 150)
                .background(Starburst(points: 14).fill(Ink.ink).frame(width: 230, height: 150).offset(x: 5, y: 7))
            // Sized by the words alone, so "TUF! 💥" stays big like "TUF!".
            let words = Quips.words(comic.word)
            Text(comic.word)
                .font(.system(size: words.contains(" ") ? 30 : words.count > 8 ? 34 : 44, weight: .black, design: .rounded).italic())
                .multilineTextAlignment(.center)
                // A single word always stays on one line (shrinks to fit); phrases may wrap.
                .lineLimit(words.contains(" ") ? 2 : 1)
                .minimumScaleFactor(0.4)
                .frame(maxWidth: 175)
                // White letters with a solid ink drop shadow read on every burst colour.
                .foregroundStyle(.white)
                .shadow(color: Ink.ink, radius: 0, x: 2.5, y: 3)
                .shadow(color: Ink.ink, radius: 0, x: -1.2, y: -1.2)
        }
        .overlay(alignment: comic.tilt < 0 ? .bottomLeading : .bottomTrailing) {
            if let golfer {
                GolferFace(id: golfer, size: 92)
                    .background(Circle().fill(Ink.ink).offset(x: 3, y: 5))
                    .rotationEffect(.degrees(-comic.tilt))
                    .offset(x: comic.tilt < 0 ? -18 : 18, y: 40)
            }
        }
        .rotationEffect(.degrees(comic.tilt))
        .scaleEffect(gone ? 1.25 : (shown ? 1 : 0.2))
        .opacity(gone ? 0 : 1)
        .onAppear {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.45)) { shown = true }
            withAnimation(.easeIn(duration: 0.25).delay(0.6)) { gone = true }
        }
    }
}

/// A spiky comic-book burst.
struct Starburst: Shape {
    let points: Int
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY)
        for i in 0..<(points * 2) {
            let a = Double(i) / Double(points * 2) * 2 * .pi - .pi / 2
            // Uneven spikes look hand drawn.
            let k = i % 2 == 0 ? (i % 4 == 0 ? 1.0 : 0.88) : 0.66
            let pt = CGPoint(x: c.x + cos(a) * r.width / 2 * k, y: c.y + sin(a) * r.height / 2 * k)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

/// "🔥 4-day streak": days in a row with today's course finished.
struct StreakBadge: View {
    let days: Int
    let best: Int

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "flame.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(Color(hex: "#ff6b2c"))
            Text("\(days)-day streak").font(.system(size: 17, weight: .black, design: .rounded))
            if best > days { Text("best \(best)").font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted) }
        }
        .foregroundStyle(Ink.ink)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Color(hex: "#fff1b8"), in: Capsule())
        .overlay(Capsule().stroke(Ink.ink, lineWidth: 2))
    }
}
