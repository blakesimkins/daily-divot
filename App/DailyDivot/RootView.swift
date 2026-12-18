import SwiftUI
import RealityKit
import DivotCore

struct RootView: View {
    /// Made once by the App and passed in. `@State private var game = Game()` here would build a
    /// spare Game (course, replay, UserDefaults writes) and SceneRig every time SwiftUI re-creates
    /// this view, which happens whenever the app goes to or from the background.
    let game: Game
    let rig: SceneRig
    @Environment(\.scenePhase) private var scenePhase
    @State private var updates: EventSubscription?
    /// Where the finger went down for the drag in progress (nil when no finger is down).
    @State private var touchStart: CGPoint?
    // Test builds: `-menu` opens the menu at launch (for screenshots).
    @State private var showMenu = ProcessInfo.processInfo.arguments.contains("-menu")
    @State private var splash = !ProcessInfo.processInfo.arguments.contains("-autoplay")

    var body: some View {
        GeometryReader { geo in
            ZStack {
                RealityView { content in
                    content.camera = .virtual
                    content.add(rig.root)
                    updates = content.subscribe(to: SceneEvents.Update.self) { event in
                        MainActor.assumeIsolated {
                            game.tick(event.deltaTime)
                            rig.update(game, dt: event.deltaTime)
                        }
                    }
                }
                .ignoresSafeArea()
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { v in
                            if touchStart != v.startLocation {
                                // SwiftUI doesn't call onEnded when a gesture is cancelled (a sheet, a call,
                                // a system swipe). A new touch arriving while the old one never ended drops
                                // the old drag, instead of carrying on from its start and maybe shooting.
                                if touchStart != nil { game.touchEnded(cancelled: true) }
                                touchStart = v.startLocation
                                game.touchBegan(v.startLocation)
                            }
                            game.touchMoved(v.location)
                        }
                        .onEnded { _ in
                            touchStart = nil
                            game.touchEnded()
                        }
                )

                HUDView(game: game, showMenu: $showMenu)

                // First time: name and golfer, before the practice hole.
                if Onboarding.shared.showWelcome {
                    WelcomeView(game: game)
                        .transition(.opacity)
                }

                // This build is too old for today's course or a challenge: ask for the update.
                if updateBlocks {
                    UpdateNeededView { showMenu = true }
                        .transition(.opacity)
                }

                // The launch picture stays a moment longer, then fades into the course.
                if splash {
                    // Same framing as the launch screen (full screen, aspect fill), so the hand-off doesn't jump.
                    Color(hex: "#58bdff")
                        .overlay(Image("LaunchFull").resizable().scaledToFill())
                        .clipped()
                        .ignoresSafeArea()
                        .transition(.opacity)
                        .allowsHitTesting(false)
                        .task {
                            try? await Task.sleep(for: .seconds(1.1))
                            withAnimation(.easeOut(duration: 0.45)) { splash = false }
                        }
                }
            }
            .onAppear {
                game.screenSize = geo.size
                Onboarding.shared.start(game)
                updateHold()
            }
            .animation(.easeOut(duration: 0.3), value: Onboarding.shared.showWelcome)
            .onChange(of: splash) { _, _ in updateHold() }
            .onChange(of: showMenu) { _, _ in updateHold() }
            .onChange(of: Onboarding.shared.showWelcome) { _, _ in updateHold() }
            // Check what this Apple Account owns at launch too (bought on another phone, refunds).
            .task { await Store.shared.refresh() }
            .onChange(of: updateBlocks) { _, _ in updateHold() }
            .onChange(of: scenePhase) { _, p in
                if p != .active { cancelTouch() }
                if p == .active { game.checkNewDay(); Reminders.shared.schedule(); Task { await Store.shared.refresh(); await Leaderboard.shared.checkBuild() } }
            }
            .onChange(of: geo.size) { _, s in game.screenSize = s }
            // A challenge alert was tapped: the menu opens and goes to Challenges.
            .onChange(of: Push.shared.openChallenges, initial: true) { _, open in
                guard open, !showMenu else { return }
                Task {
                    // Only one sheet can be up: let an open leaderboard finish closing first.
                    for _ in 0..<20 where sheetIsUp { try? await Task.sleep(for: .seconds(0.1)) }
                    showMenu = true
                }
            }
        }
        .background(Color(hex: "#7fd0ff"))
        .sheet(isPresented: $showMenu) {
            MenuView(game: game)
                .presentationDetents([.large])
        }
    }

    /// Today's course or a challenge is up, but the server wants a newer build to take its scores.
    private var updateBlocks: Bool {
        Leaderboard.shared.needsUpdate && !showMenu && (game.worldID == "daily" || game.challenge != nil)
    }
    /// The game waits while something covers it.
    private var held: Bool { splash || showMenu || Onboarding.shared.showWelcome || updateBlocks }

    private func updateHold() {
        game.onHold = held
        if held { cancelTouch() }
    }

    /// Drops a drag whose gesture was cut off (something covered the game, or the app left the front).
    private func cancelTouch() {
        guard touchStart != nil else { return }
        touchStart = nil
        game.touchEnded(cancelled: true)
    }

    private var sheetIsUp: Bool {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .contains { $0.rootViewController?.presentedViewController != nil }
    }
}
