import SwiftUI
import RealityKit
import DivotCore

struct RootView: View {
    @State private var game = Game()
    @State private var rig = SceneRig()
    @State private var updates: EventSubscription?
    @State private var touching = false
    @State private var showMenu = false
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
                            if !touching {
                                touching = true
                                game.touchBegan(v.startLocation)
                            }
                            game.touchMoved(v.location)
                        }
                        .onEnded { _ in
                            touching = false
                            game.touchEnded()
                        }
                )

                HUDView(game: game, showMenu: $showMenu)

                // The launch picture stays a moment longer, then fades into the course.
                if splash {
                    Image("LaunchFull")
                        .resizable()
                        .scaledToFill()
                        .ignoresSafeArea()
                        .transition(.opacity)
                        .allowsHitTesting(false)
                        .task {
                            try? await Task.sleep(for: .seconds(1.1))
                            withAnimation(.easeOut(duration: 0.45)) { splash = false }
                        }
                }
            }
            .onAppear { game.screenSize = geo.size }
            .onChange(of: geo.size) { _, s in game.screenSize = s }
        }
        .background(Color(hex: "#7fd0ff"))
        .sheet(isPresented: $showMenu) {
            MenuView(game: game)
                .presentationDetents([.large])
        }
    }
}
