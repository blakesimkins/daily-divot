import SwiftUI
import DivotCore

/// A hole ready to draw as a map: the hole itself and, on real courses, its aerial-photo ground as a picture.
struct HoleMapData: @unchecked Sendable, Identifiable {
    let id: Int
    let hole: Hole
    let cover: CGImage?
    /// The real hole's length, on real courses.
    let realYards: Int?
    /// The hole's number (the real number on a real course's back nine).
    var number: Int { course.number(id) }
    let course: Course

    var yardsText: String {
        let len = Int(hole.length.rounded())
        return realYards.map { "\(len) yds (\($0) real)" } ?? "\(len) yds"
    }

    /// Builds every hole of a course (and its ground picture) off the main thread.
    static func load(_ course: Course) async -> [HoleMapData] {
        await Task.detached(priority: .userInitiated) {
            course.pars.indices.map { i in
                let h = course.hole(i)
                return HoleMapData(id: i, hole: h, cover: h.cover.flatMap { WorldBuilder.coverImage($0, h.theme) },
                                   realYards: course.real?.holes[i].realYards, course: course)
            }
        }.value
    }
}

/// One hole drawn flat from above in the game's cartoon look: tee at the bottom, flag at the top,
/// the line of play dotted between them with the yards to each bend.
struct HoleMapArt: View {
    let map: HoleMapData
    var small = false
    /// Where your ball is, when the map is opened during a round.
    var ball: (x: Double, z: Double)? = nil
    var insets = EdgeInsets(top: 84, leading: 14, bottom: 18, trailing: 14)

    var body: some View {
        Canvas { ctx, size in draw(&ctx, size) }
            .accessibilityLabel("Map of hole \(map.id + 1), par \(map.hole.par), \(map.yardsText)")
    }

    private static let ink = Color(hex: SurfaceColor.ink)

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let H = map.hole, th = H.theme
        let cup = H.cup, L = max(hypot(cup.x, cup.z), 1)
        // Turn the hole so the tee-to-cup line points straight up the screen.
        let D = (x: cup.x / L, z: cup.z / L), R = (x: D.z, z: -D.x)
        func uv(_ x: Double, _ z: Double) -> (u: Double, v: Double) { (x * R.x + z * R.z, x * D.x + z * D.z) }
        let fw = H.fairwayHalfWidth, gr = H.greenRadius
        var u0 = Double.infinity, u1 = -Double.infinity
        for p in H.path {
            let q = uv(p.x, p.z)
            u0 = min(u0, q.u - fw - 10); u1 = max(u1, q.u + fw + 10)
        }
        let v0 = -14.0, v1 = L + gr + 14
        let W = size.width - insets.leading - insets.trailing, Hh = size.height - insets.top - insets.bottom
        guard W > 0, Hh > 0 else { return }
        let s = min(W / (u1 - u0), Hh / (v1 - v0))
        let cx = insets.leading + W / 2 - (u0 + u1) / 2 * s
        let cy = insets.top + v1 * s + (Hh - (v1 - v0) * s) / 2
        let world = CGAffineTransform(a: s * R.x, b: -s * D.x, c: s * R.z, d: -s * D.z, tx: cx, ty: cy)
        func screen(_ x: Double, _ z: Double) -> CGPoint { CGPoint(x: x, y: z).applying(world) }
        let px = 1 / s
        let ink = GraphicsContext.Shading.color(Self.ink)
        func col(_ hex: String) -> GraphicsContext.Shading { .color(Color(hex: hex)) }
        func round(_ w: Double) -> StrokeStyle { StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round) }
        let line = Path { p in p.addLines(H.path.map { CGPoint(x: $0.x, y: $0.z) }) }
        func circle(_ x: Double, _ z: Double, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: x - r, y: z - r, width: 2 * r, height: 2 * r)) }

        var g = ctx
        g.concatenate(world)
        let all = Path(CGRect(x: -2000, y: -2000, width: 5000, height: 5000))

        if !H.shapes.isEmpty {
            // Real course: the aerial-photo ground, then the mapped outlines (lowest priority first).
            g.fill(all, with: col(th.id == "redrock" ? SurfaceColor.of(th.oob, in: th) : (th.id == "coast" ? "#2a7fa8" : "#3f9450")))
            if let cv = H.cover, let img = map.cover {
                // The picture's first row is the far end (largest z); this context draws first rows at the smaller y.
                var c = g
                c.translateBy(x: 0, y: cv.z0 + cv.step * Double(cv.nz))
                c.scaleBy(x: 1, y: -1)
                c.draw(Image(decorative: img, scale: 1), in: CGRect(x: cv.x0, y: 0, width: cv.step * Double(cv.nx), height: cv.step * Double(cv.nz)))
            }
            for sh in H.shapes.reversed() {
                let p = Path { p in
                    for ring in sh.rings {
                        p.addLines(ring.map { CGPoint(x: $0.x, y: $0.z) })
                        p.closeSubpath()
                    }
                }
                g.fill(p, with: col(WorldBuilder.realColor(sh.kind, th)), style: FillStyle(eoFill: true))
                if [.green, .tee, .fairway, .bunker, .water].contains(sh.kind) { g.stroke(p, with: ink, style: round(px * 1.5)) }
            }
        } else if th.kind == .platform {
            g.fill(all, with: col(th.floorColor ?? "#3b3550"))
            for b in H.boxes where b.ground {
                let p = box(b)
                g.fill(p, with: col(SurfaceColor.of(b.green ? th.green : th.fair, in: th)))
                g.stroke(p, with: ink, style: round(px * 1.6))
            }
        } else {
            // Made-up terrain course: the same rings the game's ground uses (fairway, first cut, rough, beyond).
            g.fill(all, with: col(th.sea != nil ? "#2fa8e0" : SurfaceColor.of(th.oob, in: th)))
            if th.sea != nil {
                g.stroke(line, with: col("#e8c98a"), style: round(2 * (fw + 12)))
                g.fill(circle(cup.x, cup.z, gr + 22), with: col("#e8c98a"))
            }
            let grassy = th.rough == .rough
            g.stroke(line, with: col(SurfaceColor.of(th.rough, in: th)), style: round(2 * (fw + 10)))
            if grassy { g.stroke(line, with: col(SurfaceColor.firstCut), style: round(2 * (fw + 5))) }
            g.stroke(line, with: ink, style: round(2 * fw + px * 3))
            g.stroke(line, with: col(SurfaceColor.of(th.fair, in: th)), style: round(2 * fw))
            for b in H.bands {
                var c = g
                c.concatenate(CGAffineTransform(a: b.tz, b: -b.tx, c: b.tx, d: b.tz, tx: b.x, ty: b.z))
                let r = CGRect(x: -400, y: -b.halfWidth, width: 800, height: 2 * b.halfWidth)
                c.fill(Path(r), with: col(b.kind == .void ? "#1b1530" : b.kind == .lava ? "#ff6a2b" : "#3fb2f2"))
                c.stroke(Path { p in
                    p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
                    p.move(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
                }, with: ink, lineWidth: px * 1.5)
            }
            for k in H.craters {
                g.fill(circle(k.x, k.z, k.r), with: col(SurfaceColor.of(th.bunker ?? th.rough, in: th)))
                g.stroke(circle(k.x, k.z, k.r), with: ink, lineWidth: px * 1.3)
            }
            for p in H.ponds {
                g.fill(circle(p.x, p.z, p.r), with: col("#3fb2f2"))
                g.stroke(circle(p.x, p.z, p.r), with: ink, lineWidth: px * 1.5)
            }
            for b in H.bunkers {
                g.fill(circle(b.x, b.z, b.r), with: col(SurfaceColor.of(th.bunker ?? th.rough, in: th)))
                g.stroke(circle(b.x, b.z, b.r), with: ink, lineWidth: px * 1.5)
            }
            if grassy { g.fill(circle(cup.x, cup.z, gr + 3), with: col(SurfaceColor.fringe)) }
            g.fill(circle(cup.x, cup.z, gr), with: col(SurfaceColor.of(th.green, in: th)))
            g.stroke(circle(cup.x, cup.z, gr), with: ink, lineWidth: px * 1.5)
        }

        // Things standing on the course: furniture, crates, rocks, toasters...
        for b in H.boxes where !b.ground {
            let p = box(b)
            g.fill(p, with: col(b.color))
            g.stroke(p, with: ink, lineWidth: px * 1.3)
        }
        for c in H.cylinders where !c.kind.isEmpty && c.kind != "leg" {
            g.fill(circle(c.x, c.z, c.r), with: col(c.color.isEmpty ? "#c4874e" : c.color))
            g.stroke(circle(c.x, c.z, c.r), with: ink, lineWidth: px * 1.1)
        }
        // Trees as round tops with a soft shadow; little markers for spires and antennas.
        let treeKinds: [String: String] = ["tree": "#3fb459", "pine": "#2f7d5b", "palm": "#3fa34d", "plant": "#4cc35a"]
        for d in H.decor {
            if let fill = treeKinds[d.kind] {
                let r = (d.kind == "plant" ? 1.6 : 2.6) * d.scale
                g.fill(circle(d.x + r * 0.25, d.z - r * 0.3, r), with: .color(Color(hex: "#142814").opacity(0.28)))
                g.fill(circle(d.x, d.z, r), with: col(fill))
                if !small { g.stroke(circle(d.x, d.z, r), with: ink, lineWidth: px * 1.1) }
                if d.kind == "pine" { g.fill(circle(d.x, d.z, r * 0.35), with: .color(.white)) }
                else { g.fill(circle(d.x - r * 0.3, d.z + r * 0.3, r * 0.35), with: .color(.white.opacity(0.25))) }
            } else {
                g.fill(circle(d.x, d.z, 1.3), with: col(d.kind == "spire" ? "#4a1d35" : "#e8eaf2"))
            }
        }
        // The line of play, dotted.
        g.stroke(line, with: .color(.white.opacity(0.95)), style: StrokeStyle(lineWidth: px * (small ? 2 : 3), lineCap: .round, dash: [px * 0.01, px * (small ? 5 : 8)]))

        // Screen-space marks: yards to each bend, the tee, the flag and your ball.
        if !small && H.path.count > 2 {
            var acc = 0.0
            for i in 1..<(H.path.count - 1) {
                acc += hypot(H.path[i].x - H.path[i - 1].x, H.path[i].z - H.path[i - 1].z)
                let at = screen(H.path[i].x, H.path[i].z)
                let label = ctx.resolve(Text("\(Int(acc.rounded()))").font(.system(size: 12, weight: .heavy, design: .rounded)).foregroundStyle(Self.ink))
                let w = label.measure(in: CGSize(width: 100, height: 30)).width + 14
                let r = Path(roundedRect: CGRect(x: at.x - w / 2, y: at.y - 10, width: w, height: 20), cornerRadius: 10)
                ctx.fill(r, with: .color(.white)); ctx.stroke(r, with: ink, lineWidth: 2)
                ctx.draw(label, at: at)
            }
        }
        let k: CGFloat = small ? 0.6 : 1
        let tee = screen(0, 0)
        let teeBox = Path(roundedRect: CGRect(x: tee.x - 9 * k, y: tee.y - 5 * k, width: 18 * k, height: 10 * k), cornerRadius: 4 * k)
        ctx.fill(teeBox, with: .color(.white)); ctx.stroke(teeBox, with: ink, lineWidth: 2 * k)
        let f = screen(cup.x, cup.z)
        ctx.fill(Path(ellipseIn: CGRect(x: f.x - 3.5 * k, y: f.y - 1.6 * k, width: 7 * k, height: 3.2 * k)), with: ink)
        ctx.stroke(Path { p in p.move(to: f); p.addLine(to: CGPoint(x: f.x, y: f.y - 26 * k)) }, with: ink, style: StrokeStyle(lineWidth: 2.4 * k, lineCap: .round))
        let flag = Path { p in
            p.move(to: CGPoint(x: f.x, y: f.y - 26 * k)); p.addLine(to: CGPoint(x: f.x + 15 * k, y: f.y - 21 * k))
            p.addLine(to: CGPoint(x: f.x, y: f.y - 16 * k)); p.closeSubpath()
        }
        ctx.fill(flag, with: col(th.flagColor.lowercased() == "#111111" ? "#3d3652" : th.flagColor))
        ctx.stroke(flag, with: ink, style: StrokeStyle(lineWidth: 1.8 * k, lineJoin: .round))
        if let ball {
            let b = screen(ball.x, ball.z)
            let r: CGFloat = small ? 3 : 6
            ctx.fill(Path(ellipseIn: CGRect(x: b.x - r - 3, y: b.y - r - 3, width: 2 * r + 6, height: 2 * r + 6)), with: .color(Ink.yellow.opacity(0.55)))
            ctx.fill(Path(ellipseIn: CGRect(x: b.x - r, y: b.y - r, width: 2 * r, height: 2 * r)), with: .color(.white))
            ctx.stroke(Path(ellipseIn: CGRect(x: b.x - r, y: b.y - r, width: 2 * r, height: 2 * r)), with: ink, lineWidth: small ? 1.2 : 2)
        }
    }

    /// A box's footprint, turned by its yaw the same way the game turns it.
    private func box(_ b: Box) -> Path {
        let c = cos(b.yaw), s = sin(b.yaw)
        return Path(CGRect(x: -b.hx, y: -b.hz, width: 2 * b.hx, height: 2 * b.hz))
            .applying(CGAffineTransform(a: c, b: -s, c: s, d: c, tx: b.x, ty: b.z))
    }
}

/// Every hole of a course as a map: swipe the big map hole by hole, or tap a hole in the strip along the bottom.
struct HoleMapView: View {
    let course: Course
    let title: String
    var startHole = 0
    /// Your ball on the hole you're playing, when opened during a round.
    var ball: (hole: Int, x: Double, z: Double)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var maps: [HoleMapData] = []
    @State private var index: Int? = nil

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 16, weight: .black))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(.white))
                        .overlay(Circle().stroke(Ink.ink, lineWidth: 2.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                Text(title).font(.system(size: 19, weight: .black, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                if !maps.isEmpty {
                    Text("\((index ?? 0) + 1) / \(maps.count)").font(.system(size: 16, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
                }
            }
            .foregroundStyle(Ink.ink)
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)

            if maps.isEmpty {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                pager
                strip
            }
            if course.real != nil {
                Text(RealCourses.credit).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                    .padding(.bottom, 4)
            }
        }
        .background(Ink.card.ignoresSafeArea())
        .preferredColorScheme(.light)
        .task {
            guard maps.isEmpty else { return }
            maps = await HoleMapData.load(course)
            // Let the pages lay out before jumping to the starting hole.
            try? await Task.sleep(for: .milliseconds(60))
            index = startHole
        }
    }

    private var pager: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(maps) { m in
                    HoleMapArt(map: m, ball: ball?.hole == m.id ? (ball!.x, ball!.z) : nil)
                        .overlay(alignment: .topLeading) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Hole \(m.number)").font(.system(size: 24, weight: .black, design: .rounded))
                                Text("Par \(m.hole.par) · \(m.yardsText)").font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(Ink.muted)
                            }
                            .foregroundStyle(Ink.ink)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .pill(radius: 16)
                            .padding(12)
                        }
                        .overlay(alignment: .topTrailing) {
                            if ball?.hole == m.id {
                                Chip(text: "Your ball", fill: Ink.yellow).padding(16)
                            }
                        }
                        .clipped()
                        .containerRelativeFrame(.horizontal)
                        .id(m.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition(id: $index)
        .overlay(alignment: .top) { Rectangle().fill(Ink.ink).frame(height: 3) }
        .overlay(alignment: .bottom) { Rectangle().fill(Ink.ink).frame(height: 3) }
    }

    private var strip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(maps) { m in
                        let on = m.id == (index ?? 0)
                        Button {
                            withAnimation(.snappy) { index = m.id }
                        } label: {
                            VStack(spacing: 2) {
                                HoleMapArt(map: m, small: true, ball: ball?.hole == m.id ? (ball!.x, ball!.z) : nil,
                                           insets: EdgeInsets(top: 6, leading: 3, bottom: 4, trailing: 3))
                                    .frame(width: 50, height: 70)
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                Text("\(m.id + 1)").font(.system(size: 14, weight: .black, design: .rounded))
                                    .padding(.bottom, 3)
                            }
                            .padding(3)
                            .background(RoundedRectangle(cornerRadius: 13).fill(on ? Ink.yellow : .white))
                            .overlay(RoundedRectangle(cornerRadius: 13).stroke(on ? Ink.ink : Ink.ink.opacity(0.3), lineWidth: 2.5))
                            .offset(y: on ? -4 : 0)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Ink.ink)
                        .accessibilityLabel("Hole \(m.number), par \(m.hole.par)")
                        .id(m.id)
                    }
                }
                .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 10)
            }
            .scrollIndicators(.hidden)
            .onChange(of: index) { _, i in
                guard let i else { return }
                withAnimation(.snappy) { proxy.scrollTo(i, anchor: .center) }
            }
        }
    }
}
