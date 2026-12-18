import SwiftUI
import DivotCore

/// First time in Dimple: pick a name and a golfer, play one coached practice hole, then on to today's course.
/// Learn by playing: the coach's tips only appear as each thing comes up. Skippable, and replayable from Settings.
/// The practice hole never counts: no leaderboard, no stats, no badges.
@MainActor @Observable
final class Onboarding {
    static let shared = Onboarding()

    /// 0 = never started, 1 = welcome done (practice hole next), 2 = finished or skipped.
    private static let key = "dd.onboarding"
    private var stage: Int = UserDefaults.standard.integer(forKey: Onboarding.key) {
        didSet { UserDefaults.standard.set(stage, forKey: Onboarding.key) }
    }

    /// The practice hole should start at launch (left half-played, or `-practice` in test builds).
    static var resumesPractice: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-practice") { return true }
        #endif
        return UserDefaults.standard.integer(forKey: key) == 1
    }

    /// The welcome screen (name + golfer) is up.
    var showWelcome = false

    /// Called once the game is on screen. New players get the welcome; players who already
    /// have holes on this phone (from before onboarding existed) never see it.
    func start(_ game: Game) {
        let args = ProcessInfo.processInfo.arguments
        #if DEBUG
        // Test builds: `-onboarding` shows it every launch (for screenshots and testing).
        if args.contains("-onboarding") { stage = 0; showWelcome = true; return }
        // `-practice` goes straight to the practice hole (add -autoplay to watch the coach's tips); Game starts it.
        if args.contains("-practice") { return }
        #endif
        // Screenshot and test launches go straight to what they asked for.
        if game.autoplay || args.contains("-menu") || args.contains("-world") { return }
        if stage == 0 && (game.stats.holes > 0 || game.dailyThru > 0) { stage = 2 }
        if stage == 0 { showWelcome = true }
        // The app was closed during the practice hole: pick it up again.
        else if stage == 1 && !game.tutorial { game.startTutorial() }
    }

    /// Welcome done: the practice hole starts.
    func welcomeDone(_ game: Game) {
        stage = max(stage, 1)
        showWelcome = false
        game.startTutorial()
    }

    /// Skip it all (from the welcome screen or the practice hole).
    func skip(_ game: Game) {
        stage = 2
        showWelcome = false
        if game.tutorial { game.endTutorial() }
    }

    /// Practice hole finished (or left for another course).
    func finished() { stage = 2 }

    /// Settings: see it all again.
    func replay() { showWelcome = true }
}

// MARK: welcome screen

/// One screen: the name friends see on the leaderboard, and a golfer face.
struct WelcomeView: View {
    let game: Game
    @State private var name = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var typing: Bool
    private var lb: Leaderboard { .shared }

    /// Asking for a name only makes sense with a leaderboard and no player yet.
    private var needsName: Bool { lb.enabled && lb.player == nil && !lb.restoring }
    private var nameOK: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Ink.cream.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Welcome to Dimple").font(.system(size: 34, weight: .black, design: .rounded))
                        Text("A new 9-hole course every day. Same holes for everyone.")
                            .font(.system(size: 17, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                    }
                    .padding(.top, 34)

                    nameSection

                    VStack(alignment: .leading, spacing: 10) {
                        label("Pick your golfer", "Just for looks. Everyone swings the same. Win badges to unlock more.")
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                            ForEach(Golfer.all.filter { $0.shelf == .free }) { g in golferCell(g) }
                        }
                    }

                    Button(action: go) {
                        Text(busy ? "Joining…" : "Let's go")
                            .font(.system(size: 22, weight: .black, design: .rounded))
                            .foregroundStyle(Ink.ink)
                            .frame(maxWidth: .infinity, minHeight: 58)
                            .clay(Ink.yellow, radius: 18)
                    }
                    .buttonStyle(.plain)
                    .disabled(busy || lb.restoring || (needsName && !nameOK))
                    .opacity(busy || lb.restoring || (needsName && !nameOK) ? 0.55 : 1)
                    .padding(.top, 4)

                    Text("Next: one practice hole with a few tips. It doesn't count.")
                        .font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
                .foregroundStyle(Ink.ink)
                .padding(.horizontal, 22)
                .padding(.bottom, 30)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)

            Button("Skip") { Onboarding.shared.skip(game) }
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .foregroundStyle(Ink.muted)
                .padding(.horizontal, 18).padding(.vertical, 12)
        }
        .preferredColorScheme(.light)
    }

    @ViewBuilder private var nameSection: some View {
        if needsName {
            VStack(alignment: .leading, spacing: 10) {
                label("Your name", "Shown on the leaderboard. No sign-up needed.")
                TextField("", text: $name, prompt: Text("e.g. Sandtrap Sam").foregroundStyle(Ink.muted))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($typing)
                    .padding(14)
                    .background(.white, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Ink.ink, lineWidth: 2))
                    .onChange(of: name) { _, v in if v.count > 16 { name = String(v.prefix(16)) } }
                if let error {
                    Text(error).font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(Color(hex: "#d1243f"))
                }
            }
        } else if lb.restoring {
            HStack(spacing: 10) {
                ProgressView()
                Text("Finding your account…").font(.system(size: 16, weight: .bold, design: .rounded)).foregroundStyle(Ink.muted)
            }
        } else if let me = lb.player {
            HStack(spacing: 10) {
                GolferFace(id: game.golfer, size: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Playing as \(me.name)").font(.system(size: 18, weight: .black, design: .rounded))
                    Text("Change your name any time in Settings.").font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                }
            }
        }
    }

    private func label(_ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 20, weight: .black, design: .rounded))
            Text(sub).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
        }
    }

    private func golferCell(_ g: Golfer) -> some View {
        let on = game.golfer == g.id
        return Button {
            if !on { Haptics.tick() }
            game.golfer = g.id
        } label: {
            VStack(spacing: 3) {
                GolferFace(id: g.id, size: 58)
                Text(g.name).font(.system(size: 13, weight: .heavy, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(Ink.ink)
            .padding(.vertical, 8).padding(.horizontal, 3)
            .frame(maxWidth: .infinity)
            .clay(on ? Ink.yellow : Ink.card, radius: 16)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(g.name + ". " + g.bio)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func go() {
        typing = false
        guard needsName else { Onboarding.shared.welcomeDone(game); return }
        busy = true
        error = nil
        Task {
            let ok = await lb.createPlayer(name: name.trimmingCharacters(in: .whitespaces))
            busy = false
            if ok { Onboarding.shared.welcomeDone(game) }
            else { error = (lb.lastError ?? "Couldn't join the leaderboard.") + " Try again, or tap Skip and join later." }
        }
    }
}

// MARK: coach on the practice hole

/// The tips, in the order they usually come up on the practice hole.
enum CoachStep: Hashable {
    case aim, spin, club, putt

    var text: String {
        switch self {
        case .aim: return "Put your finger anywhere and drag down. The further you pull, the harder you hit. Pull a little left or right to aim, then let go."
        case .spin: return "Quick, while it flies! Swipe down for backspin so it stops. Swipe up for topspin so it runs."
        case .club: return "Pick a club down here. Driver goes far. Iron goes high and stops sooner. We've picked the best one for you."
        case .putt: return "On the green, putt. Pull back gently. The dashes show where it will roll."
        }
    }
}

/// Coach's speech bubble, near the top so the course and the clubs stay clear.
struct CoachBubble: View {
    let step: CoachStep
    @State private var bob = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            GolferFace(id: "coach", size: 46)
            VStack(alignment: .leading, spacing: 8) {
                Text(step.text)
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                gesture
            }
        }
        .foregroundStyle(Ink.ink)
        .padding(14)
        .frame(maxWidth: 340, alignment: .leading)
        .pill(radius: 18)
        .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { bob = true } }
        .accessibilityElement(children: .combine)
    }

    /// A small moving picture of the gesture, where there is one.
    @ViewBuilder private var gesture: some View {
        switch step {
        case .aim:
            Image(systemName: "hand.point.up.left.fill")
                .font(.system(size: 24, weight: .bold))
                .offset(y: bob ? 14 : -2)
                .frame(height: 34, alignment: .top)
                .accessibilityHidden(true)
        case .spin:
            HStack(spacing: 6) {
                Image(systemName: "arrow.down").offset(y: bob ? 6 : -6)
                Text("backspin").font(.system(size: 13, weight: .black, design: .rounded)).foregroundStyle(Color(hex: "#3a86ff"))
                Image(systemName: "arrow.up").offset(y: bob ? -6 : 6).padding(.leading, 8)
                Text("topspin").font(.system(size: 13, weight: .black, design: .rounded)).foregroundStyle(Color(hex: "#ff7a00"))
            }
            .font(.system(size: 18, weight: .black))
            .accessibilityHidden(true)
        case .club:
            Image(systemName: "arrow.down")
                .font(.system(size: 22, weight: .black))
                .offset(y: bob ? 6 : 0)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
        case .putt:
            EmptyView()
        }
    }
}

/// End of the practice hole: well done, and on to today's real course.
struct TutorialDoneCard: View {
    let game: Game

    var body: some View {
        let n = game.cards.last ?? 0
        let par = game.hole.par
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                GolferFace(id: game.golfer, size: 52)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Practice hole · par \(par)").font(.system(size: 14, weight: .black, design: .rounded)).foregroundStyle(Ink.muted)
                    Text(n >= HolePlay.maxStrokes ? "You've got the hang of it" : n == 1 ? "Hole in one!" : Game.scoreName(n - par))
                        .font(.system(size: 28, weight: .black, design: .rounded))
                }
            }
            Text("\(n) \(n == 1 ? "shot" : "shots"). You're ready.")
                .font(.system(size: 17, weight: .black, design: .rounded))
            VStack(alignment: .leading, spacing: 4) {
                Text("Now today's course").font(.system(size: 20, weight: .black, design: .rounded))
                Text(game.dailyDoneToday ? "You've played today's course. A new one comes tomorrow."
                                         : "Same 9 holes for everyone today. One try.")
                    .font(.system(size: 16, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
            }
            .padding(.top, 4)
            Button { game.endTutorial() } label: {
                Text(game.dailyDoneToday ? "Back to today's course" : "Play today's course")
                    .font(.system(size: 22, weight: .black, design: .rounded))
                    .foregroundStyle(Ink.ink)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Ink.yellow, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Ink.ink, lineWidth: 3))
            }
            .buttonStyle(.plain)
            Button("Try the practice hole again") { game.startTutorial() }
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(Ink.muted)
                .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Ink.ink)
        .padding(20)
        .frame(maxWidth: 440)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Ink.ink, lineWidth: 4))
        .background(RoundedRectangle(cornerRadius: 24).fill(Ink.ink).offset(y: 8))
    }
}
