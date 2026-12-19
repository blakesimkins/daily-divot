import Foundation

/// Places trees, furniture, rooftop clutter and other obstacles. Order of random draws matches the web game.
enum PropPlacer {
    static func place(_ H: Hole, _ r: inout SeededRandom, _ okT: (Double) -> Bool) {
        let th = H.theme, len = H.length, fw = H.fairwayHalfWidth, gr = H.greenRadius

        func box(x: Double, y: Double, z: Double, hx: Double, hy: Double, hz: Double, yaw: Double = 0,
                 s: Surface = .wood, k: String, col: String = "#c4874e") {
            H.boxes.append(Box(x: x, y: y, z: z, hx: hx, hy: hy, hz: hz, yaw: yaw, surface: s, kind: k, color: col))
        }
        func clearOfGreen(_ p: PathPoint) -> Bool { hyp(p.x - H.cup.x, p.z - H.cup.z) > gr + 5 && hyp(p.x, p.z) > 16 }
        func ground(_ p: PathPoint) -> Double? { th.kind == .platform ? H.top(p.x, p.z, groundOnly: true) : H.height(p.x, p.z) }
        func inBandZone(_ p: PathPoint, _ pad: Double) -> Bool {
            H.bands.contains { abs((p.x - $0.x) * $0.tx + (p.z - $0.z) * $0.tz) < $0.halfWidth + pad }
        }
        func inPondZone(_ p: PathPoint, _ pad: Double) -> Bool { H.ponds.contains { hyp(p.x - $0.x, p.z - $0.z) < $0.r + pad } }

        // Props along both edges of the fairway.
        func edge(_ step: Double, _ fn: (PathPoint, Double, inout SeededRandom) -> Void) {
            var t = -10.0
            while t < len + 30 {
                for sd in [-1.0, 1.0] {
                    if r.next() < 0.35 { continue }
                    let p = H.along(t, sd * (fw + 4 + r.next() * 14))
                    if !clearOfGreen(p) { continue }
                    guard let y = ground(p), y >= -20 else { continue }
                    if inBandZone(p, 4) || inPondZone(p, 4) { continue }
                    if let sea = th.sea, y < sea + 0.3 { continue }
                    fn(p, y, &r)
                }
                t += step * (0.6 + r.next() * 0.8)
            }
        }
        // Obstacles in play.
        func obst(_ n: Int, _ fn: (PathPoint, Double, Double, inout SeededRandom) -> Void) {
            for _ in 0..<max(0, n) {
                let t = 40 + r.next() * (len - 90)
                if !okT(t) { continue }
                let p = H.along(t, (r.next() - 0.5) * fw * 1.3)
                if !clearOfGreen(p) { continue }
                guard let y = ground(p) else { continue }
                if inBandZone(p, 6) || inPondZone(p, 6) { continue }
                fn(p, y, Trig.atan2(p.tx, p.tz), &r)
            }
        }
        func count(_ base: Int, _ span: Double) -> Int { Int(Double(base) + r.next() * span) }

        switch th.props {
        case .tree:
            edge(26) { p, y, r in
                let s = 0.8 + r.next() * 0.6
                H.cylinders.append(Cylinder(x: p.x, z: p.z, r: 0.7 * s, y0: y - 1, y1: y + 5 * s, surface: .wood))
                H.decor.append(Decor(kind: "tree", x: p.x, y: y, z: p.z, scale: s))
            }
        case .pine:
            edge(24) { p, y, r in
                let s = 0.8 + r.next() * 0.6
                H.cylinders.append(Cylinder(x: p.x, z: p.z, r: 0.6 * s, y0: y - 1, y1: y + 6 * s, surface: .wood))
                H.decor.append(Decor(kind: "pine", x: p.x, y: y, z: p.z, scale: s))
            }
            obst(count(1, 2)) { p, y, a, r in
                box(x: p.x, y: y + 1.6, z: p.z, hx: 2.2, hy: 2, hz: 2.2, yaw: a + r.next(), s: .ice, k: "ice", col: "#bdefff")
            }
        case .rocks:
            obst(count(2, 3)) { p, y, _, r in
                let s = 1.6 + r.next() * 1.6
                box(x: p.x, y: y + s * 0.6, z: p.z, hx: s, hy: s, hz: s, yaw: r.next() * 3, s: .rock, k: "rock", col: "#6e5864")
            }
            edge(40) { p, y, r in H.decor.append(Decor(kind: "spire", x: p.x, y: y, z: p.z, scale: 0.7 + r.next() * 0.8)) }
        case .moon:
            obst(count(1, 2)) { p, y, a, _ in
                box(x: p.x, y: y + 1.8, z: p.z, hx: 3.5, hy: 2, hz: 2.4, yaw: a, s: .metal, k: "module", col: "#e8eaf2")
            }
            edge(70) { p, y, _ in H.decor.append(Decor(kind: "antenna", x: p.x, y: y, z: p.z, scale: 1)) }
        case .cove:
            edge(28) { p, y, r in
                let s = 0.8 + r.next() * 0.5
                H.cylinders.append(Cylinder(x: p.x, z: p.z, r: 0.5, y0: y - 1, y1: y + 7 * s, surface: .wood))
                H.decor.append(Decor(kind: "palm", x: p.x, y: y, z: p.z, scale: s))
            }
            obst(count(1, 3)) { p, y, a, r in
                if r.next() < 0.5 {
                    box(x: p.x, y: y + 1, z: p.z, hx: 1.2, hy: 1.2, hz: 1.2, yaw: a + r.next(), s: .wood, k: "crate", col: "#a8743f")
                } else {
                    H.cylinders.append(Cylinder(x: p.x, z: p.z, r: 1, y0: y - 0.5, y1: y + 2.2, surface: .bounce, kind: "barrel", color: "#8f5a33"))
                }
            }
            for b in H.bands where r.next() < 0.75 {
                let off = (r.next() - 0.5) * fw
                box(x: b.x - b.tz * off, y: b.base - 0.6, z: b.z + b.tx * off, hx: 1.6, hy: 0.35, hz: b.halfWidth + 5,
                    yaw: Trig.atan2(b.tx, b.tz), s: .wood, k: "dock", col: "#b98b57")
            }
        case .furniture:
            obst(count(3, 3)) { p, y, a, r in
                let k = r.next()
                if k < 0.3 {
                    box(x: p.x, y: y + 1.3, z: p.z, hx: 9, hy: 1.3, hz: 3.5, yaw: a, s: .bounce, k: "couch", col: "#5b7cfa")
                } else if k < 0.55 {
                    let yw = a + r.next() * 0.6
                    box(x: p.x, y: y + 4.2, z: p.z, hx: 6, hy: 0.4, hz: 4, yaw: yw, s: .wood, k: "table", col: "#b97a44")
                    let c = Trig.cos(yw), s = Trig.sin(yw)
                    for (u, v) in [(-5.4, -3.4), (5.4, -3.4), (-5.4, 3.4), (5.4, 3.4)] {
                        H.cylinders.append(Cylinder(x: p.x + u * c + v * s, z: p.z - u * s + v * c, r: 0.45, y0: y, y1: y + 3.8,
                                                    surface: .wood, kind: "leg", color: "#8a5630"))
                    }
                } else if k < 0.75 {
                    let n = Int(3 + r.next() * 4)
                    let cols = ["#e45b5b", "#5b7cfa", "#ffd23f", "#4cc35a", "#b07cff"]
                    for i in 0..<n {
                        let bx = p.x + (r.next() - 0.5) * 0.6
                        let bz = p.z + (r.next() - 0.5) * 0.6
                        let byaw = a + (r.next() - 0.5) * 0.4
                        box(x: bx, y: y + 0.6 + Double(i) * 1.2, z: bz, hx: 2.2, hy: 0.6, hz: 3, yaw: byaw, s: .wood, k: "book", col: cols[i % 5])
                    }
                } else {
                    let yaw = r.next() * 3
                    let col = ["#ff5a5f", "#3a86ff", "#ffd23f", "#4cc35a"][r.int(4)]
                    box(x: p.x, y: y + 1.5, z: p.z, hx: 1.5, hy: 1.5, hz: 1.5, yaw: yaw, s: .wood, k: "block", col: col)
                }
            }
            edge(55) { p, y, r in H.decor.append(Decor(kind: "plant", x: p.x, y: y, z: p.z, scale: 0.8 + r.next() * 0.5)) }
        case .roof, .kitchen:
            let platforms = H.boxes.filter { $0.ground && !$0.green }
            for b in platforms {
                if r.next() < 0.35 { continue }
                let off = (r.next() - 0.5) * b.hx * 1.2, al = (r.next() - 0.5) * b.hz * 1.2
                let c = Trig.cos(b.yaw), s = Trig.sin(b.yaw)
                let px = b.x + off * c + al * s, pz = b.z - off * s + al * c, y = b.y + b.hy
                if hyp(px, pz) < 14 { continue }
                let k = r.next()
                if th.props == .roof {
                    if k < 0.45 {
                        box(x: px, y: y + 1.4, z: pz, hx: 2.6, hy: 1.4, hz: 1.8, yaw: b.yaw, s: .metal, k: "ac", col: "#c3cad8")
                    } else if k < 0.75 {
                        H.cylinders.append(Cylinder(x: px, z: pz, r: 2.3, y0: y, y1: y + 7, surface: .wood, kind: "tank", color: "#a8683c"))
                    } else {
                        box(x: px, y: y + 4, z: pz, hx: 5, hy: 3, hz: 0.4, yaw: b.yaw + (r.next() < 0.5 ? 0 : Double.pi / 2),
                            s: .bounce, k: "sign", col: "#ff5d8f")
                    }
                } else {
                    if k < 0.4 {
                        box(x: px, y: y + 1.7, z: pz, hx: 2.4, hy: 1.7, hz: 1.5, yaw: b.yaw + r.next() * 0.5, s: .metal, k: "toaster", col: "#dfe3ea")
                    } else if k < 0.7 {
                        box(x: px, y: y + 3.5, z: pz, hx: 1.8, hy: 3.5, hz: 0.9, yaw: b.yaw + r.next(), s: .wood, k: "cereal", col: "#ffcf3f")
                    } else {
                        H.cylinders.append(Cylinder(x: px, z: pz, r: 1.4, y0: y, y1: y + 3, surface: .bounce, kind: "jar", color: "#9be3c3"))
                    }
                }
            }
        }
    }
}
