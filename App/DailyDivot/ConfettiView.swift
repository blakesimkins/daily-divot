import SwiftUI

/// Confetti burst for great shots, birdies, eagles and holes in one.
/// Bigger results get more pieces, a second burst and gold.
struct ConfettiView: View {
    let celebration: Celebration
    var delay: Double = 0
    @State private var start = Date()
    @State private var ps: [Piece] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Piece {
        var x0, vx, vy, spin, phase, size, delay: Double
        var color: Color
        var round: Bool
    }

    private static let palette: [Color] = ["#ffd23f", "#ff4d4d", "#3a86ff", "#4cc35a", "#ff7a00", "#c39bff", "#ffffff"].map { Color(hex: $0) }
    private static let gold: [Color] = ["#ffd23f", "#ffe98a", "#f4b400", "#ffffff"].map { Color(hex: $0) }

    /// Made once when the burst appears, so redraws of the screen don't reshuffle it.
    private func makePieces() -> [Piece] {
        var rng = SystemRandomNumberGenerator()
        func r(_ a: Double, _ b: Double) -> Double { Double.random(in: a...b, using: &rng) }
        let k = celebration.kind
        let count = switch k { case .great: 70; case .birdie: 120; case .eagle: 200; case .ace: 260 }
        let bursts = k == .great || k == .birdie ? 1 : 2
        let colors = k == .ace || k == .eagle ? Self.gold + Self.palette : Self.palette
        return (0..<count).map { i in
            let burst = Double(i % bursts)
            return Piece(x0: r(0.3, 0.7), vx: r(-0.55, 0.55), vy: r(-1.5, -0.8), spin: r(-9, 9), phase: r(0, 6.3),
                         size: r(6, 12), delay: delay + burst * 0.45,
                         color: colors[Int(r(0, Double(colors.count) - 0.001))], round: r(0, 1) < 0.3)
        }
    }

    var body: some View {
        if reduceMotion {
            EmptyView()
        } else {
            TimelineView(.animation) { tl in
                Canvas { ctx, size in
                    let t = tl.date.timeIntervalSince(start)
                    for p in ps {
                        let tt = t - p.delay
                        guard tt > 0, tt < 3.2 else { continue }
                        // Launched up from the lower middle, then gravity and a little drag and flutter.
                        let g = 1.6, drag = exp(-tt * 0.9)
                        let x = (p.x0 + p.vx * (1 - drag) / 0.9 + 0.02 * sin(tt * 6 + p.phase)) * size.width
                        let y = (0.62 + p.vy * (1 - drag) / 0.9 + 0.5 * g * tt * tt * 0.35) * size.height
                        let alpha = min(1, max(0, (3.2 - tt) / 0.6))
                        var c = ctx
                        c.opacity = alpha
                        c.translateBy(x: x, y: y)
                        c.rotate(by: .radians(p.spin * tt + p.phase))
                        let w = p.size, h = p.round ? p.size : p.size * 0.5 * abs(cos(tt * 7 + p.phase)) + 1
                        let rect = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
                        c.fill(p.round ? Path(ellipseIn: rect) : Path(rect), with: .color(p.color))
                    }
                }
            }
            .onAppear {
                start = Date()
                ps = makePieces()
            }
        }
    }
}
