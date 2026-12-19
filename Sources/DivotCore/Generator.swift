import Foundation

/// A day's nine holes. Built lazily and cached.
public final class Course: @unchecked Sendable {
    public static let parLayout = [4, 3, 5, 4, 4, 3, 4, 5, 4]

    public let date: String
    public let theme: Theme
    public let pars: [Int]
    /// Set for a real course (see RealCourses); nil for Dimple's own generated courses.
    public let real: RealCourse?
    let seeds: [Int32]
    private var built: [Int: Hole] = [:]
    private let lock = NSLock()

    public var totalPar: Int { pars.reduce(0, +) }
    /// The number shown for hole `i` (0-based): the real hole number on a real course's back nine.
    public func number(_ i: Int) -> Int { real.map { $0.holes.indices.contains(i) ? $0.holes[i].number : i + 1 } ?? i + 1 }

    /// The official course for a date (same for every player).
    public convenience init(date: String) {
        self.init(date: date, seed: divotHash("divot3:" + date), theme: nil)
    }

    /// A course from any seed, e.g. for practice rounds. Theme defaults to the date's world.
    public init(date: String, seed: UInt32, theme: Theme?) {
        var r = SeededRandom(seed: seed)
        self.date = date
        self.theme = theme ?? Themes.forDate(date)
        var pars = Course.parLayout
        var i = pars.count - 1
        while i > 0 {
            let j = r.int(i + 1)
            pars.swapAt(i, j)
            i -= 1
        }
        self.pars = pars
        self.real = nil
        self.seeds = pars.map { _ in toInt32(r.next() * 4e9) }
    }

    /// A real course. Same holes every day; only the wind changes with the date.
    public init(real: RealCourse, date: String) {
        self.date = date
        self.theme = real.themeValue
        self.pars = real.holes.map(\.par)
        self.real = real
        // Seeded by the real hole number, so a hole looks the same in any nine (and as it did before 18 holes).
        self.seeds = real.holes.map { Int32(bitPattern: divotHash("real:\(real.id):\($0.number - 1)")) }
    }

    public func hole(_ i: Int) -> Hole {
        lock.lock(); defer { lock.unlock() }
        if let h = built[i] { return h }
        var r = SeededRandom(seed: seeds[i])
        if let real {
            var w = SeededRandom(seed: divotHash("wind:\(real.id):\(date):\(real.holes[i].number - 1)"))
            let h = HoleGenerator.real(theme: theme, hole: real.holes[i], rng: &r, wind: &w)
            h.realCourseID = real.id
            h.spinRules = CourseDate.dayNumber(date) >= HoleGenerator.spinFromDay
            built[i] = h
            return h
        }
        let h = HoleGenerator.generate(theme: theme, par: pars[i], rng: &r)
        // Sloped greens start on a set day, so rounds already played (and older app versions) keep replaying the same.
        h.greenBreaks = theme.kind == .terrain && CourseDate.dayNumber(date) >= HoleGenerator.breaksFromDay
        // Ponds that run into each other share one water level from a set day (same reason).
        if theme.kind == .terrain && CourseDate.dayNumber(date) >= HoleGenerator.pondsFromDay { h.joinPonds() }
        // Softer roll-out and swipe spin start on a set day too (every world).
        h.spinRules = CourseDate.dayNumber(date) >= HoleGenerator.spinFromDay
        built[i] = h
        return h
    }
}

enum HoleGenerator {
    /// First course day with sloped greens: 2026-12-18 (day 18). Same constant as core.js `BRK_DAY`.
    public static let breaksFromDay = 18
    /// First course day where touching ponds share one (the lowest) water level: 2026-12-20 (day 20).
    /// Same constant as core.js `POND_DAY`.
    public static let pondsFromDay = 20
    /// First course day with the softer roll-out and mid-air swipe spin: 2026-12-17 (day 17; moved up from day 22 at Blake's request).
    /// Same constant as core.js `SPIN_DAY`.
    public static let spinFromDay = 17
    static func generate(theme th: Theme, par: Int, rng r: inout SeededRandom) -> Hole {
        let L: Double = par == 3 ? 115 + r.next() * 55 : (par == 4 ? 255 + r.next() * 75 : 390 + r.next() * 70)
        let nSeg = par == 3 ? 1 : (par == 4 ? 2 : 3)
        var path: [(x: Double, z: Double)] = [(0, 0)]
        var yaw = (r.next() - 0.5) * 0.3, x = 0.0, z = 0.0
        for i in 0..<nSeg {
            let l = L / Double(nSeg) * (nSeg > 1 ? 0.8 + r.next() * 0.4 : 1)
            if i > 0 {
                let sgn: Double = r.next() < 0.5 ? -1 : 1
                yaw += sgn * (0.25 + r.next() * 0.4)
            }
            x += Trig.sin(yaw) * l
            z += Trig.cos(yaw) * l
            path.append((x, z))
        }
        let H = Hole(theme: th, par: par, path: path)
        let len = H.length
        H.phase = (0..<4).map { _ in r.next() * 6.3 }
        let f0 = 0.018 + r.next() * 0.012, f1 = 0.02 + r.next() * 0.012, f2 = 0.045 + r.next() * 0.02
        H.freq = [f0, f1, f2]
        let ws = (r.next() * 2 - 1) * 3.5 * th.wind, wa = r.next() * Double.pi * 2
        H.wind = (Trig.sin(wa) * ws, Trig.cos(wa) * ws)

        let okT = { (t: Double) in t > 35 && t < len - 28 }
        func nIn(_ a: ClosedRange<Int>?) -> Int {
            guard let a else { return 0 }
            return a.lowerBound + Int(floor(r.next() * Double(a.upperBound - a.lowerBound + 1)))
        }
        let fw = H.fairwayHalfWidth, gr = H.greenRadius, cup = H.cup

        if th.kind == .terrain {
            for i in 0..<nIn(th.bunkers) {
                let nearGreen = i == 0 || r.next() < 0.3
                var px: Double, pz: Double
                if nearGreen {
                    let a = r.next() * Double.pi * 2
                    px = cup.x + Trig.sin(a) * (gr + 4); pz = cup.z + Trig.cos(a) * (gr + 4)
                } else {
                    let t = 60 + r.next() * (len - 110)
                    let sgn: Double = r.next() < 0.5 ? -1 : 1
                    let p = H.along(t, sgn * (fw * 0.5 + r.next() * fw * 0.7))
                    px = p.x; pz = p.z
                }
                H.bunkers.append(Bunker(x: px, z: pz, r: 4 + r.next() * 3.5, depth: 1.3))
            }
            for _ in 0..<nIn(th.craters) {
                let t = 40 + r.next() * (len - 80)
                let p = H.along(t, (r.next() - 0.5) * fw * 1.6)
                let cr = 6 + r.next() * 8
                H.craters.append(Crater(x: p.x, z: p.z, r: cr, depth: 2 + r.next() * 1.5))
            }
            for _ in 0..<nIn(th.ponds) {
                let t = par == 3 ? len - gr - 14 - r.next() * 20 : 50 + r.next() * (len - 100)
                if !okT(t) { continue }
                let p = H.along(t, (r.next() - 0.5) * fw * 1.2)
                let rr = min(9 + r.next() * 8, hyp(p.x - cup.x, p.z - cup.z) - gr - 5, hyp(p.x, p.z) - 14)
                if rr > 5 { H.ponds.append(Pond(x: p.x, z: p.z, r: rr)) }
            }
            if let bd = th.bands {
                let a = bd.count.lowerBound, b = bd.count.upperBound
                var n = a + Int(floor(r.next() * Double(b - a + 1)))
                if par == 3 && n == 0 { n = 1 }
                var used: [Double] = []
                for _ in 0..<n {
                    let t = par == 3 ? len * 0.4 + r.next() * len * 0.2 : 45 + r.next() * (len - 95)
                    if !okT(t) || t > len - gr - 26 || used.contains(where: { abs($0 - t) < 40 }) { continue }
                    used.append(t)
                    let p = H.point(at: t)
                    let w = bd.width
                    H.bands.append(Band(x: p.x, z: p.z, tx: p.tx, tz: p.tz,
                                        halfWidth: (w.lowerBound + r.next() * (w.upperBound - w.lowerBound)) / 2, kind: bd.kind))
                }
            }
        } else {
            var t = -25.0, top = 0.0
            while t < len + 25 {
                let seg = th.segment.lowerBound + r.next() * (th.segment.upperBound - th.segment.lowerBound)
                var t1 = t + seg
                if t1 > len - 30 || len + 25 - t1 < 40 { t1 = len + 25 }
                let last = t1 >= len + 25
                addRun(H, t, t1, top, last)
                if last { break }
                t = t1 + th.gap.lowerBound + r.next() * (th.gap.upperBound - th.gap.lowerBound)
                top = clamp(top + (r.next() - 0.5) * 2 * th.step, -12, 12)
            }
        }

        if th.kind == .terrain {
            H.teeY = H.baseHeight(0, 0)
            H.cupBase = H.baseHeight(cup.x, cup.z)
            for i in H.ponds.indices { H.ponds[i].base = H.baseHeight(H.ponds[i].x, H.ponds[i].z) }
            for i in H.bands.indices { H.bands[i].base = H.baseHeight(H.bands[i].x, H.bands[i].z) }
            H.cup.y = H.height(cup.x, cup.z)
            H.tee.y = H.height(0, 0)
        } else {
            H.cup.y = H.top(cup.x, cup.z) ?? 0
            H.tee.y = H.top(0, 0) ?? 0
        }
        PropPlacer.place(H, &r, okT)
        return H
    }

    static func addRun(_ H: Hole, _ t0: Double, _ t1: Double, _ top: Double, _ last: Bool) {
        let th = H.theme, path = H.path, w = H.fairwayHalfWidth + 3
        var acc = 0.0
        let n = path.count
        for i in 1..<n {
            let a = path[i - 1], b = path[i], l = hyp(b.x - a.x, b.z - a.z)
            let s0 = max(t0, i == 1 ? -1e9 : acc), s1 = min(t1, i == n - 1 ? 1e9 : acc + l)
            if s1 > s0 {
                let tx = (b.x - a.x) / l, tz = (b.z - a.z) / l, m = (s0 + s1) / 2 - acc
                let cx = a.x + tx * m, cz = a.z + tz * m
                let palette = ["#6b5b95", "#5a4a7a", "#7c6aa8", "#4f6d8f"]
                let col = th.id == "city" ? palette[Int(toInt32(abs(cx * 7 + cz * 3))) % 4] : "#4f7898"
                H.boxes.append(Box(x: cx, y: top - 40, z: cz, hx: w, hy: 40, hz: (s1 - s0) / 2 + (s1 < t1 ? w * 0.4 : 0),
                                   yaw: Trig.atan2(tx, tz), surface: th.fair, kind: "bld", ground: true, green: last, color: col))
            }
            acc += l
        }
    }
}
