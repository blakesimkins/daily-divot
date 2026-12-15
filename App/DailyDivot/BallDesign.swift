import SwiftUI
import RealityKit

/// A ball the player designs: a body colour, an accent colour and a pattern.
struct BallDesign: Codable, Equatable {
    enum Pattern: String, Codable, CaseIterable, Identifiable {
        case plain, line, band, half, dots, swirl
        var id: String { rawValue }
        var name: String {
            switch self {
            case .plain: return "Plain"
            case .line: return "Line"
            case .band: return "Band"
            case .half: return "Half"
            case .dots: return "Dots"
            case .swirl: return "Swirl"
            }
        }
    }

    var body: String
    var accent: String
    var pattern: Pattern
    /// What the player drew on the ball: a PNG the size of the ball's texture (transparent where nothing is drawn).
    var paint: Data? = nil
    /// The side of the ball the drawing is on (a direction), turned toward you on the tee and in swatches.
    var front: [Float]? = nil

    static let classic = BallDesign(body: "#ffffff", accent: "#ff4f6e", pattern: .plain)

    /// Cheerful colours to pick from, matching the game's palette.
    static let palette = ["#ffffff", "#ffd23f", "#ff9f1c", "#ff5a1f", "#ff4f6e", "#ff8fb8",
                          "#c39bff", "#3a86ff", "#4fc3f7", "#7be0c3", "#78db6a", "#22163a"]

    static func colorName(_ hex: String) -> String {
        let names = ["White", "Sunshine", "Orange", "Lava", "Coral", "Pink", "Lilac", "Blue", "Sky", "Mint", "Grass", "Midnight"]
        return palette.firstIndex(of: hex).map { names[$0] } ?? "Custom colour"
    }

    /// Is the point on the ball at unit direction (x, y, z) the accent colour?
    func isAccent(_ x: Float, _ y: Float, _ z: Float) -> Bool {
        switch pattern {
        case .plain: return false
        case .line: return abs(y) < 0.035
        case .band: return abs(y) < 0.22
        case .half: return y < 0
        case .dots:
            for p in BallDesign.dotCentres where x * p.x + y * p.y + z * p.z > 0.93 { return true }
            return false
        case .swirl:
            let a = atan2(z, x)
            return sin(a * 2 + y * 5) > 0.45
        }
    }

    /// Twelve evenly spread spots for the Dots pattern.
    static let dotCentres: [SIMD3<Float>] = {
        let n = 12, golden = Float.pi * (3 - Float(5).squareRoot())
        return (0..<n).map { i in
            let y = 1 - 2 * (Float(i) + 0.5) / Float(n), r = (1 - y * y).squareRoot(), a = golden * Float(i)
            return [r * cos(a), y, r * sin(a)]
        }
    }()
}

extension BallStyle {
    var design: BallDesign {
        let c = colors
        return BallDesign(body: c.body, accent: c.stripe ?? c.body, pattern: c.stripe == nil ? .plain : .line)
    }
}

/// A flat drawing of a design, for the menu and the ball maker.
struct DesignSwatch: View {
    let design: BallDesign
    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2
            let cx = size.width / 2, cy = size.height / 2
            // Draw the front half of the ball: each pixel's direction on the sphere, coloured by pattern.
            let step: CGFloat = max(0.5, r / 90)
            let body = Color(hex: design.body), accent = Color(hex: design.accent)
            let paint = BallPaint.decode(design.paint)
            // Turn the drawn side toward you.
            var turn = simd_quatf(angle: 0, axis: [0, 1, 0])
            if paint != nil, let f = design.front, f.count == 3 {
                turn = simd_quatf(from: simd_normalize(SIMD3<Float>(0, -0.34, 0.94)), to: simd_normalize(SIMD3<Float>(f[0], f[1], f[2])))
            }
            let bodyRGB = BallTexture.rgb(design.body), accentRGB = BallTexture.rgb(design.accent)
            var y: CGFloat = -r
            while y < r {
                var x: CGFloat = -r
                while x < r {
                    let nx = Float((x + step / 2) / r), ny = Float(-(y + step / 2) / r)
                    let d = nx * nx + ny * ny
                    if d < 1 {
                        let nz = (1 - d).squareRoot()
                        // Tilt a little so the pattern reads like a ball, not a flat disc.
                        let t0 = turn.act(SIMD3<Float>(nx, ny * 0.94 - nz * 0.34, ny * 0.34 + nz * 0.94))
                        let tx = t0.x, ty = t0.y, tz = t0.z
                        let isAccent = design.isAccent(tx, ty, tz)
                        var c = isAccent ? accent : body
                        if let paint {
                            // The player's drawing, from the same texture the 3D ball uses.
                            let (fi, fj) = BallTexture.texel([tx, ty, tz])
                            let o = (min(BallTexture.h - 1, Int(fj)) * BallTexture.w + min(BallTexture.w - 1, Int(fi))) * 4
                            let a = Float(paint[o + 3]) / 255
                            if a > 0 {
                                let b = isAccent ? accentRGB : bodyRGB
                                let m = b + (SIMD3<Float>(Float(paint[o]), Float(paint[o + 1]), Float(paint[o + 2])) / 255 - b) * a
                                c = Color(red: Double(m.x), green: Double(m.y), blue: Double(m.z))
                            }
                        }
                        ctx.fill(Path(CGRect(x: cx + x, y: cy + y, width: step + 0.6, height: step + 0.6)), with: .color(c))
                    }
                    x += step
                }
                y += step
            }
            // Shading toward the lower right, a soft glow top left and a small shine, so it reads as round.
            let circle = Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
            ctx.fill(circle, with: .radialGradient(Gradient(stops: [.init(color: .white.opacity(0.28), location: 0),
                                                                    .init(color: .clear, location: 0.45),
                                                                    .init(color: .black.opacity(0.32), location: 1)]),
                                                    center: CGPoint(x: cx - r * 0.38, y: cy - r * 0.42), startRadius: 0, endRadius: r * 1.75))
            let shine = Path(ellipseIn: CGRect(x: cx - r * 0.55, y: cy - r * 0.62, width: r * 0.36, height: r * 0.24))
            ctx.fill(shine, with: .color(.white.opacity(0.55)))
        }
        .overlay(DimpleDots().clipShape(Circle()))
        .clipShape(Circle())
        .overlay(Circle().stroke(.black.opacity(0.12), lineWidth: 1))
    }
}

/// The ball maker: pick a body colour, a pattern and an accent colour, and see it as you go.
struct BallMakerView: View {
    let game: Game
    @State private var design: BallDesign
    @State private var painter: BallPainter
    @State private var drawing = false
    @State private var brushColor = "#22163a"
    @State private var thick = false
    @Environment(\.dismiss) private var dismiss

    init(game: Game) {
        self.game = game
        _design = State(initialValue: game.customDesign)
        _painter = State(initialValue: BallPainter(design: game.customDesign))
    }

    var body: some View {
        VStack(spacing: 0) {
            // The ball stays on screen while you pick colours below it.
            VStack(spacing: 10) {
                BallStudioView(painter: painter, drawing: drawing, brushColor: brushColor, brushSize: thick ? 0.13 : 0.055)
                    .frame(height: 250)
                Picker("Mode", selection: $drawing) {
                    Label("Spin", systemImage: "rotate.3d").tag(false)
                    Label("Draw", systemImage: "pencil.tip").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
                .padding(.bottom, 12)
            }
            .background(Color(hex: "#f3ede2"))
            .onChange(of: drawing) { Haptics.tick() }

            ScrollView {
                VStack(spacing: 22) {
                    if drawing {
                        section("Pen colour") { colorRow($brushColor) }
                        HStack(spacing: 10) {
                            Picker("Pen size", selection: $thick) {
                                Text("Thin").tag(false)
                                Text("Thick").tag(true)
                            }
                            .pickerStyle(.segmented)
                            Button { painter.undo(); Haptics.tick() } label: { Image(systemName: "arrow.uturn.backward") }
                                .buttonStyle(.bordered).disabled(!painter.canUndo)
                            Button("Clear") { painter.clear(); Haptics.tick() }
                                .buttonStyle(.bordered).disabled(!painter.hasPaint)
                        }
                    } else {
                        section("Colour") { colorRow($design.body) }
                        section("Pattern") {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                                ForEach(BallDesign.Pattern.allCases) { p in
                                    Button {
                                        design.pattern = p
                                        Haptics.tick()
                                    } label: {
                                        VStack(spacing: 6) {
                                            DesignSwatch(design: BallDesign(body: design.body, accent: design.accent, pattern: p))
                                                .frame(width: 48, height: 48)
                                                .overlay(Circle().stroke(design.pattern == p ? Ink.yellow : .clear, lineWidth: 4).padding(-5))
                                            Text(p.name).font(.system(size: 13, weight: .heavy, design: .rounded))
                                        }
                                        .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if design.pattern != .plain {
                            section("Pattern colour") { colorRow($design.accent) }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
            }
        }
        .onChange(of: design) { painter.setDesign(design) }
        .navigationTitle("Make your ball")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Use this ball") {
                    var d = design
                    d.paint = painter.encoded()
                    d.front = d.paint == nil ? nil : painter.drawingFront()
                    game.useCustomDesign(d)
                    Haptics.tick()
                    dismiss()
                }
                .bold()
            }
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 15, weight: .heavy, design: .rounded)).foregroundStyle(.secondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func colorRow(_ value: Binding<String>) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 7), spacing: 10) {
            ForEach(BallDesign.palette, id: \.self) { hex in
                Button {
                    value.wrappedValue = hex
                    Haptics.tick()
                } label: {
                    Circle().fill(Color(hex: hex))
                        .frame(width: 36, height: 36)
                        .overlay(Circle().stroke(.black.opacity(0.15), lineWidth: 1))
                        .overlay(Circle().stroke(value.wrappedValue == hex ? Ink.ink : .clear, lineWidth: 3).padding(-4))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(BallDesign.colorName(hex))
            }
            // Any other colour.
            ColorPicker("", selection: Binding(
                get: { Color(hex: value.wrappedValue) },
                set: { value.wrappedValue = UIColor($0).hexString }
            ), supportsOpacity: false)
            .labelsHidden()
            .frame(width: 36, height: 36)
        }
    }
}

extension UIColor {
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        let c = { (v: CGFloat) in Int((max(0, min(1, v)) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", c(r), c(g), c(b))
    }
}
