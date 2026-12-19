import SwiftUI
import DivotCore

// The clubhouse menu's building blocks and the screens it opens: your bag, courses,
// past rounds and settings. Look: cream page, clay cards with a thick ink outline
// and a solid drop under them.

extension Ink {
    static let cream = Color(hex: "#fbefd6")
    static let rule = Color(hex: "#eadfca")
    static let good = Color(hex: "#1f8a4c")
}

private struct Clay: ViewModifier {
    var fill: Color
    var radius: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(fill, in: shape)
            .clipShape(shape)
            .overlay(shape.stroke(Ink.ink, lineWidth: 3))
            .background(shape.fill(Ink.ink).offset(y: 4))
            .padding(.bottom, 4)
    }
}

extension View {
    /// A clay card: ink outline and a solid shadow under it.
    func clay(_ fill: Color = Ink.card, radius: CGFloat = 22) -> some View {
        modifier(Clay(fill: fill, radius: radius))
    }
}

struct Chip: View {
    let text: String
    var fill: Color = Ink.card
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .heavy, design: .rounded))
            .foregroundStyle(Ink.ink)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(fill, in: Capsule())
            .overlay(Capsule().stroke(Ink.ink, lineWidth: 2))
    }
}

struct SectionHead<Destination: View>: View {
    let title: String
    let destination: (() -> Destination)?

    init(title: String, @ViewBuilder destination: @escaping () -> Destination) {
        self.title = title
        self.destination = destination
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 21, weight: .black, design: .rounded))
            Spacer()
            if let destination {
                NavigationLink { destination() } label: {
                    Text("See all").font(.system(size: 15, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
                }
            }
        }
        .foregroundStyle(Ink.ink)
        .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 10)
    }
}

extension SectionHead where Destination == EmptyView {
    init(title: String) {
        self.title = title
        self.destination = nil
    }
}

struct StatTile: View {
    let label: String
    let value: String
    var sub: String? = nil
    var good = false

    var body: some View {
        VStack(spacing: 0) {
            Text(label.uppercased())
                .font(.system(size: 11, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
            Text(value)
                .font(.system(size: 24, weight: .black, design: .rounded))
                .foregroundStyle(good ? Ink.good : Ink.ink)
                .minimumScaleFactor(0.6).lineLimit(1)
            if let sub {
                Text(sub).font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(Ink.muted)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .padding(.vertical, 10).padding(.horizontal, 4)
        .frame(maxWidth: .infinity, minHeight: 82)
        .clay(radius: 18)
        .accessibilityElement(children: .combine)
    }
}

// MARK: pictures

/// A little postcard of a world: its sky, hills, ground and a flag, plus a hint of what makes it different.
struct CourseArt: View {
    let theme: Theme

    var body: some View {
        Canvas { ctx, size in
            // Draw in a 160 x 100 box, scaled to fill.
            let s = max(size.width / 160, size.height / 100)
            ctx.translateBy(x: (size.width - 160 * s) / 2, y: (size.height - 100 * s) / 2)
            ctx.scaleBy(x: s, y: s)
            let ink = GraphicsContext.Shading.color(Ink.ink)
            let line: CGFloat = 1.5
            let id = theme.id
            let far = Color(hex: theme.farColor), band = Color(hex: theme.bandColor)

            ctx.fill(Path(CGRect(x: -40, y: -40, width: 240, height: 180)),
                     with: .linearGradient(Gradient(colors: [Color(hex: theme.skyTop), Color(hex: theme.skyBottom)]),
                                           startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: 100)))
            if id == "moon" {
                for (x, y) in [(20.0, 12.0), (46, 24), (70, 8), (98, 18), (150, 26), (148, 34), (12, 34), (40, 30)] {
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8)), with: .color(.white))
                }
                let m = Path(ellipseIn: CGRect(x: 62, y: 25, width: 15, height: 15))
                ctx.fill(m, with: .color(Color(hex: "#cfe0ff"))); ctx.stroke(m, with: ink, lineWidth: line)
            } else if ["links", "glacier", "cove", "wasatch", "redrock", "coast", "lowcountry"].contains(id) {
                ctx.fill(Path(ellipseIn: CGRect(x: 66, y: 27, width: 13, height: 13)), with: .color(Color(hex: "#fff6c9").opacity(0.9)))
            }
            if id == "city" {
                for (x, w, h) in [(4.0, 18.0, 40.0), (26, 14, 48), (44, 20, 34), (112, 16, 46), (132, 24, 38)] {
                    let r = Path(CGRect(x: x, y: 78 - h, width: w, height: h))
                    ctx.fill(r, with: .color(far)); ctx.stroke(r, with: ink, lineWidth: line)
                }
            } else {
                if id == "house" {
                    let back = Path(roundedRect: CGRect(x: 96, y: 34, width: 60, height: 30), cornerRadius: 8)
                    ctx.fill(back, with: .color(Color(hex: "#9b7bff"))); ctx.stroke(back, with: ink, lineWidth: line)
                } else if id == "kitchen" {
                    let t = Path(roundedRect: CGRect(x: 108, y: 30, width: 34, height: 26), cornerRadius: 6)
                    ctx.fill(t, with: .color(Color(hex: "#e9e2d0"))); ctx.stroke(t, with: ink, lineWidth: line)
                    ctx.fill(Path(CGRect(x: 114, y: 26, width: 8, height: 5)), with: ink)
                    ctx.fill(Path(CGRect(x: 128, y: 26, width: 8, height: 5)), with: ink)
                }
                if id == "wasatch" {
                    // Snow-capped peaks behind the course.
                    for (x, w, h) in [(-14.0, 70.0, 46.0), (40, 80, 56), (104, 76, 44)] {
                        var m = Path(); m.move(to: CGPoint(x: x, y: 64)); m.addLine(to: CGPoint(x: x + w / 2, y: 64 - h)); m.addLine(to: CGPoint(x: x + w, y: 64)); m.closeSubpath()
                        ctx.fill(m, with: .color(far)); ctx.stroke(m, with: ink, lineWidth: line)
                        var cap = Path(); cap.move(to: CGPoint(x: x + w / 2 - w * 0.12, y: 64 - h * 0.76)); cap.addLine(to: CGPoint(x: x + w / 2, y: 64 - h))
                        cap.addLine(to: CGPoint(x: x + w / 2 + w * 0.12, y: 64 - h * 0.76)); cap.closeSubpath()
                        ctx.fill(cap, with: .color(.white)); ctx.stroke(cap, with: ink, lineWidth: line)
                    }
                } else if id == "redrock" {
                    // Flat-topped red mesas.
                    for (x, w, h) in [(-10.0, 58.0, 30.0), (60, 44, 40), (118, 54, 26)] {
                        let m = Path(roundedRect: CGRect(x: x, y: 64 - h, width: w, height: h + 20), cornerRadius: 4)
                        ctx.fill(m, with: .color(far)); ctx.stroke(m, with: ink, lineWidth: line)
                    }
                }
                var hills = Path()
                hills.move(to: CGPoint(x: -10, y: 64))
                hills.addCurve(to: CGPoint(x: 90, y: 56), control1: CGPoint(x: 30, y: 40), control2: CGPoint(x: 60, y: 46))
                hills.addCurve(to: CGPoint(x: 170, y: 50), control1: CGPoint(x: 120, y: 66), control2: CGPoint(x: 140, y: 40))
                hills.addLine(to: CGPoint(x: 170, y: 140)); hills.addLine(to: CGPoint(x: -10, y: 140)); hills.closeSubpath()
                let hillColor = id == "redrock" ? Color(hex: "#e0a070") : (["wasatch", "coast", "lowcountry"].contains(id) ? Color(hex: "#6fb873") : far)
                ctx.fill(hills, with: .color(hillColor)); ctx.stroke(hills, with: ink, lineWidth: line)
                if id == "cove" || id == "coast" {
                    // Open sea in front of the far islands (or below the cliffs).
                    let sea = Path(CGRect(x: -40, y: 58, width: 240, height: 90))
                    ctx.fill(sea, with: .color(band)); ctx.stroke(sea, with: ink, lineWidth: line)
                }
                if id == "house" {
                    let seat = Path(roundedRect: CGRect(x: 90, y: 52, width: 72, height: 16), cornerRadius: 6)
                    ctx.fill(seat, with: .color(Color(hex: "#8b63ff"))); ctx.stroke(seat, with: ink, lineWidth: line)
                }
            }
            if id == "cove" {
                let sand = Path(ellipseIn: CGRect(x: 22, y: 66, width: 116, height: 28))
                ctx.fill(sand, with: .color(Color(hex: "#f2d48f"))); ctx.stroke(sand, with: ink, lineWidth: line)
                let grass = Path(ellipseIn: CGRect(x: 38, y: 68, width: 88, height: 18))
                ctx.fill(grass, with: .color(Color(hex: "#7cc98a"))); ctx.stroke(grass, with: ink, lineWidth: line)
            } else if id == "city" {
                let roof = Path(CGRect(x: 58, y: 62, width: 70, height: 60))
                ctx.fill(roof, with: .color(band)); ctx.stroke(roof, with: ink, lineWidth: line)
                let green = Path(ellipseIn: CGRect(x: 64, y: 59, width: 60, height: 10))
                ctx.fill(green, with: .color(Color(hex: "#8fe08a"))); ctx.stroke(green, with: ink, lineWidth: line)
            } else {
                var ground = Path()
                ground.move(to: CGPoint(x: -10, y: 80))
                ground.addCurve(to: CGPoint(x: 170, y: 76), control1: CGPoint(x: 40, y: 66), control2: CGPoint(x: 110, y: 70))
                ground.addLine(to: CGPoint(x: 170, y: 140)); ground.addLine(to: CGPoint(x: -10, y: 140)); ground.closeSubpath()
                ctx.fill(ground, with: .color(band)); ctx.stroke(ground, with: ink, lineWidth: line)
                if id == "lava" {
                    var river = Path()
                    river.move(to: CGPoint(x: -10, y: 90))
                    river.addCurve(to: CGPoint(x: 170, y: 86), control1: CGPoint(x: 40, y: 82), control2: CGPoint(x: 90, y: 98))
                    river.addLine(to: CGPoint(x: 170, y: 140)); river.addLine(to: CGPoint(x: -10, y: 140)); river.closeSubpath()
                    ctx.fill(river, with: .color(Color(hex: "#ff9a3c")))
                }
                ctx.fill(Path(ellipseIn: CGRect(x: 70, y: 68, width: 52, height: 12)), with: .color(.white.opacity(0.35)))
            }
            // Flag.
            var pole = Path(); pole.move(to: CGPoint(x: 100, y: 73)); pole.addLine(to: CGPoint(x: 100, y: 44))
            ctx.stroke(pole, with: ink, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            var flag = Path(); flag.move(to: CGPoint(x: 100, y: 44)); flag.addLine(to: CGPoint(x: 116, y: 49)); flag.addLine(to: CGPoint(x: 100, y: 54)); flag.closeSubpath()
            ctx.fill(flag, with: .color(Color(hex: theme.flagColor)))
            ctx.stroke(flag, with: ink, style: StrokeStyle(lineWidth: line, lineJoin: .round))
            ctx.fill(Path(ellipseIn: CGRect(x: 96.6, y: 72, width: 6.8, height: 2.8)), with: ink)
        }
        .accessibilityHidden(true)
    }
}

/// A golf bag holding your clubs (in their style) with your ball in the pocket.
struct BagArt: View {
    let clubStyle: ClubStyle
    let ball: BallDesign
    var bagColor = Color(hex: "#ff6b5a")

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let k = min(w / 120, h / 170)
            ZStack(alignment: .topLeading) {
                // Clubs poke out of the top, fanned a little.
                ForEach(0..<3, id: \.self) { i in
                    ClubArt(club: [ClubChoice.driver, .iron, .putter][i], style: clubStyle)
                        .frame(width: 34 * k, height: 91 * k)
                        .rotationEffect(.degrees(Double(i - 1) * 12), anchor: .bottom)
                        .offset(x: (24 + Double(i) * 26) * k, y: 2 * k)
                }
                Canvas { ctx, _ in
                    ctx.scaleBy(x: k, y: k)
                    let ink = GraphicsContext.Shading.color(Ink.ink)
                    var body = Path()
                    body.move(to: CGPoint(x: 22, y: 44)); body.addLine(to: CGPoint(x: 98, y: 44))
                    body.addLine(to: CGPoint(x: 92, y: 160)); body.addQuadCurve(to: CGPoint(x: 28, y: 160), control: CGPoint(x: 60, y: 168))
                    body.closeSubpath()
                    ctx.fill(body, with: .color(bagColor)); ctx.stroke(body, with: ink, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
                    ctx.fill(Path(roundedRect: CGRect(x: 18, y: 38, width: 84, height: 16), cornerRadius: 8), with: ink)
                    var band = Path(); band.move(to: CGPoint(x: 26, y: 84)); band.addLine(to: CGPoint(x: 95, y: 84))
                    band.addLine(to: CGPoint(x: 94, y: 98)); band.addLine(to: CGPoint(x: 27, y: 98)); band.closeSubpath()
                    ctx.fill(band, with: .color(Ink.yellow)); ctx.stroke(band, with: ink, lineWidth: 2.5)
                    var pocket = Path(); pocket.move(to: CGPoint(x: 34, y: 108))
                    pocket.addQuadCurve(to: CGPoint(x: 86, y: 108), control: CGPoint(x: 60, y: 104))
                    pocket.addLine(to: CGPoint(x: 84, y: 144)); pocket.addQuadCurve(to: CGPoint(x: 36, y: 144), control: CGPoint(x: 60, y: 150))
                    pocket.closeSubpath()
                    ctx.fill(pocket, with: .color(.white.opacity(0.25))); ctx.stroke(pocket, with: ink, lineWidth: 2.5)
                    var strap = Path(); strap.move(to: CGPoint(x: 98, y: 60))
                    strap.addQuadCurve(to: CGPoint(x: 94, y: 132), control: CGPoint(x: 118, y: 92))
                    ctx.stroke(strap, with: ink, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                }
                DesignSwatch(design: ball)
                    .frame(width: 26 * k, height: 26 * k)
                    .overlay(Circle().stroke(Ink.ink, lineWidth: 2.5 * k))
                    .offset(x: 47 * k, y: 113 * k)
            }
            .frame(width: 120 * k, height: 170 * k)
            .position(x: w / 2, y: h / 2)
        }
        .aspectRatio(120 / 170, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct CourseTile: View {
    let theme: Theme
    let best: RoundRecord?
    var playing = false
    /// A real course's name, shown instead of the look's.
    var name: String? = nil
    /// Needs the All Worlds purchase.
    var locked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CourseArt(theme: theme)
                .frame(width: 150, height: 96)
                .overlay(alignment: .topLeading) { if playing { Chip(text: "Playing", fill: Ink.yellow).padding(8) } }
                .overlay(alignment: .bottomLeading) { if locked { LockChip().padding(8).padding(.bottom, 3) } }
                .overlay(alignment: .bottom) { Rectangle().fill(Ink.ink).frame(height: 3) }
            VStack(alignment: .leading, spacing: 1) {
                Text(name ?? theme.name).font(.system(size: 15, weight: .heavy, design: .rounded)).lineLimit(1).minimumScaleFactor(0.75).frame(height: 20)
                Text(best.map { "Best \($0.strokes) (\(RoundLog.toParText($0.toPar)))" } ?? "Not played yet")
                    .font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(width: 150, alignment: .leading)
        }
        .foregroundStyle(Ink.ink)
        .clay(radius: 18)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name ?? theme.name). " + (locked ? "Needs All Worlds. " : "") + (best.map { "Best \($0.strokes)" } ?? "Not played yet"))
    }
}

struct PastRoundsList: View {
    let rounds: [RoundRecord]

    var body: some View {
        VStack(spacing: 0) {
            if rounds.isEmpty {
                Text("Finish a round of nine and it shows up here.")
                    .font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            ForEach(rounds.indices, id: \.self) { i in
                if i > 0 { Rectangle().fill(Ink.rule).frame(height: 2) }
                RoundRow(round: rounds[i])
            }
        }
        .clay()
    }
}

struct RoundRow: View {
    let round: RoundRecord

    var body: some View {
        let theme = Themes.byID(round.theme) ?? Themes.all[0]
        let name = RealCourses.byID(round.world).map { $0.hasEighteen ? "\($0.name) · \($0.nine.label)" : $0.name } ?? theme.name
        HStack(spacing: 12) {
            CourseArt(theme: theme)
                .frame(width: 52, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Ink.ink, lineWidth: 2))
            VStack(alignment: .leading, spacing: 1) {
                Text(Self.when(round.date)).font(.system(size: 16, weight: .heavy, design: .rounded))
                Text((round.isDaily ? "Daily · " : "\(name) · ") + "\(round.strokes)")
                    .font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
            }
            Spacer()
            Text(RoundLog.toParText(round.toPar))
                .font(.system(size: 22, weight: .black, design: .rounded))
                .foregroundStyle(round.toPar < 0 ? Ink.good : Ink.ink)
        }
        .foregroundStyle(Ink.ink)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    static func when(_ date: String) -> String {
        let today = CourseDate.dayNumber(CourseDate.today())
        switch today - CourseDate.dayNumber(date) {
        case 0: return "Today"
        case 1: return "Yesterday"
        default: return MenuView.dayLabel(date)
        }
    }
}

// MARK: screens

/// Your bag: club looks and balls. Looks only, nothing changes how the ball flies.
struct BagView: View {
    let game: Game

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 16) {
                    BagArt(clubStyle: game.clubStyle, ball: game.ballDesign).frame(width: 96, height: 136)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(game.clubStyle.name) clubs, " + (game.usingCustom ? "your own ball" : "\(game.ballStyle.name) ball"))
                            .font(.system(size: 22, weight: .black, design: .rounded))
                        Text("What you tee off with. Looks only, every club hits the same.")
                            .font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                    }
                    Spacer(minLength: 0)
                }
                .padding(16)
                .clay(Color(hex: "#ffe1dc"))
                .padding(.horizontal, 16).padding(.top, 8)

                head("Golfer", "Looks only")
                let me = Golfer.find(game.golfer)
                HStack(spacing: 14) {
                    GolferFace(id: game.golfer, size: 76)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(me?.name ?? "Pick a golfer").font(.system(size: 22, weight: .black, design: .rounded))
                        Text(me?.bio ?? "").font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Shows next to your name for friends. Every golfer swings the same.")
                            .font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Ink.ink)
                .padding(14)
                .clay()
                .padding(.horizontal, 16)
                GolferShelves(game: game)

                let openClubs = ClubStyle.allCases.filter { $0.unlocked(game.stats) }.count
                head("Clubs", "\(openClubs) of \(ClubStyle.allCases.count)")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(ClubStyle.allCases) { style in clubSet(style) }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 6)
                }

                head("Balls", nil)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                    ForEach(BallStyle.allCases) { style in
                        ballButton(style.name, style.design, on: !game.usingCustom && game.ballStyle == style) { game.ballStyle = style }
                    }
                    ballButton("Yours", game.customDesign, on: game.usingCustom) { game.useCustomDesign(game.customDesign) }
                }
                .padding(.horizontal, 16)

                NavigationLink { BallMakerView(game: game) } label: {
                    Label("Make your own ball", systemImage: "paintbrush.pointed.fill")
                        .font(.system(size: 18, weight: .black, design: .rounded))
                        .foregroundStyle(Ink.ink)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .clay(Ink.yellow, radius: 18)
                }
                .buttonStyle(.plain)
                .padding(16).padding(.bottom, 24)
            }
        }
        .background(Ink.cream.ignoresSafeArea())
        .navigationTitle("Your bag")
    }

    private func head(_ t: String, _ right: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(t).font(.system(size: 21, weight: .black, design: .rounded))
            Spacer()
            if let right { Text(right).font(.system(size: 15, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted) }
        }
        .foregroundStyle(Ink.ink)
        .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 6)
    }

    private func clubSet(_ style: ClubStyle) -> some View {
        let open = style.unlocked(game.stats)
        let on = game.clubStyle == style
        return Button { if open { game.clubStyle = style; Haptics.tick() } } label: {
            VStack(spacing: 4) {
                HStack(spacing: -4) {
                    ForEach([ClubChoice.driver, .iron, .putter], id: \.self) { c in
                        ClubArt(club: c, style: style).frame(width: 30, height: 80)
                    }
                }
                .frame(height: 50, alignment: .top).clipped()
                .opacity(open ? 1 : 0.3)
                                HStack(spacing: 4) {
                    if !open { Image(systemName: "lock.fill").font(.system(size: 12, weight: .bold)) }
                    Text(style.name).font(.system(size: 15, weight: .heavy, design: .rounded))
                }
                if !open {
                    Text(style.unlockHint).font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(Ink.muted)
                        .multilineTextAlignment(.center).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(Ink.ink)
            .padding(10)
            .frame(width: 112, height: 128, alignment: .top)
            .clay(radius: 18)
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(on ? Ink.yellow : .clear, lineWidth: 4).padding(-4).padding(.bottom, 4))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.name + (open ? "" : ", locked. " + style.unlockHint))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func ballButton(_ name: String, _ design: BallDesign, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                DesignSwatch(design: design).frame(width: 46, height: 46)
                    .overlay(Circle().stroke(Ink.ink, lineWidth: 3))
                Text(name).font(.system(size: 14, weight: .heavy, design: .rounded))
            }
            .foregroundStyle(Ink.ink)
            .frame(maxWidth: .infinity).padding(.vertical, 12)
            .clay(radius: 18)
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(on ? Ink.yellow : .clear, lineWidth: 4).padding(-4).padding(.bottom, 4))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Every world as a big picture card. Tapping one starts a round there.
struct CoursesView: View {
    let game: Game
    let onPlay: () -> Void
    /// A locked world that was tapped: shows the All Worlds offer, then its round setup once bought.
    @State private var wanted: String?
    @State private var showOffer = false
    /// The world whose round setup (wind, greens, rain) is open.
    @State private var setupFor: String?

    private func tap(_ id: String) {
        if Store.shared.canPlay(id) { setupFor = id } else { wanted = id; showOffer = true }
    }
    @State private var mapOf: MapTarget?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("The daily course changes every day and counts for the leaderboard. Worlds are for practice and fun.")
                    .font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                    .padding(.horizontal, 4)
                if Store.selling && !Store.shared.ownsAllWorlds {
                    Button { wanted = nil; showOffer = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "lock.open.fill").font(.system(size: 20, weight: .black))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Unlock all worlds").font(.system(size: 18, weight: .black, design: .rounded))
                                Text("One-time \(Store.shared.price). Pinecrest Links is always free.")
                                    .font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.system(size: 15, weight: .black))
                        }
                        .foregroundStyle(Ink.ink)
                        .padding(14)
                        .clay(Ink.yellow)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(Themes.all, id: \.id) { th in
                    Button { tap(th.id) } label: { card(th, id: th.id, name: th.name, blurb: th.blurb) }
                        .buttonStyle(.plain)
                        .overlay(alignment: .topTrailing) { MapButton(label: true) { mapOf = MapTarget(id: th.id) } }
                }
                Text("Real courses").font(.system(size: 21, weight: .black, design: .rounded)).foregroundStyle(Ink.ink)
                    .padding(.horizontal, 4).padding(.top, 10)
                Text("Real courses: every hole's shape, par, bunkers and water, shrunk to Dimple size. Play the front nine, the back nine or all 18.")
                    .font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                    .padding(.horizontal, 4)
                ForEach(RealCourses.all) { rc in
                    Button { tap(rc.id) } label: {
                        card(rc.themeValue, id: rc.id, name: rc.name,
                             blurb: "\(rc.city) · par \(rc.par) · \(rc.realYards.formatted()) real yards")
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .topTrailing) { MapButton(label: true) { mapOf = MapTarget(id: rc.id) } }
                }
                Text(RealCourses.credit)
                    .font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                    .padding(.horizontal, 4)
            }
            .padding(16).padding(.bottom, 24)
        }
        .background(Ink.cream.ignoresSafeArea())
        .navigationTitle("Courses")
        .sheet(isPresented: $showOffer) {
            AllWorldsView { if let w = wanted { Task { try? await Task.sleep(for: .seconds(0.45)); setupFor = w } } }
        }
        .navigationDestination(item: $setupFor) { w in RoundSetupView(game: game, world: w, onPlay: onPlay) }
        .sheet(item: $mapOf) { t in
            HoleMapView(course: Game.makeCourse(t.id), title: MapTarget.title(t.id))
                .presentationDetents([.large])
        }
    }

    private func card(_ th: Theme, id: String, name: String, blurb: String) -> some View {
        let best = game.roundLog.best(world: id)
        return VStack(spacing: 0) {
            CourseArt(theme: th)
                .frame(height: 120)
                .overlay(alignment: .topLeading) { if RealCourses.baseID(game.worldID) == id { Chip(text: "Playing", fill: Ink.yellow).padding(10) } }
                .overlay(alignment: .bottomLeading) { if !Store.shared.canPlay(id) { LockChip().padding(10).padding(.bottom, 3) } }
                .overlay(alignment: .bottom) { Rectangle().fill(Ink.ink).frame(height: 3) }
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(size: 19, weight: .black, design: .rounded))
                    Text(blurb).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                        .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("BEST").font(.system(size: 11, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
                    Text(best.map { RoundLog.toParText($0.toPar) } ?? "–")
                        .font(.system(size: 20, weight: .black, design: .rounded))
                        .foregroundStyle((best?.toPar ?? 0) < 0 ? Ink.good : Ink.ink)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
        }
        .foregroundStyle(Ink.ink)
        .clay()
    }
}

/// Best scores, the streak calendar and every finished round.
struct RoundsView: View {
    let game: Game

    var body: some View {
        let log = game.roundLog
        let best = log.best(nineOnly: true)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    StatTile(label: "Best 9", value: best.map { RoundLog.toParText($0.toPar) } ?? "–",
                             sub: best.map { RealCourses.byID($0.world)?.name ?? Themes.byID($0.theme)?.name ?? "" }, good: (best?.toPar ?? 0) < 0)
                    StatTile(label: "Average", value: log.average().map { Self.avgText($0) } ?? "–",
                             sub: log.rounds.isEmpty ? nil : "last \(min(10, log.rounds.count))")
                    StatTile(label: "Streak", value: "\(game.stats.streak)", sub: "best \(max(game.stats.bestStreak ?? 0, game.stats.streak))")
                }
                .padding(.horizontal, 16).padding(.top, 8)

                MonthCalendar(played: log.playedDays)
                    .padding(16)
                    .clay()
                    .padding(.horizontal, 16).padding(.top, 14)

                Text("Past rounds").font(.system(size: 21, weight: .black, design: .rounded))
                    .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 10)
                PastRoundsList(rounds: log.rounds)
                    .padding(.horizontal, 16).padding(.bottom, 32)
            }
            .foregroundStyle(Ink.ink)
        }
        .background(Ink.cream.ignoresSafeArea())
        .navigationTitle("Your rounds")
    }

    static func avgText(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        if abs(r) < 0.05 { return "E" }
        return (r < 0 ? "−" : "+") + String(format: "%.1f", abs(r))
    }
}

/// This month's days, filled in where a round was finished.
struct MonthCalendar: View {
    let played: Set<Int>

    var body: some View {
        // Gregorian, like the course days in `played` (a Hebrew or Islamic month wouldn't line up).
        let cal = CourseDate.calendar
        let now = Date()
        let comps = cal.dateComponents([.year, .month, .day], from: now)
        let todayN = comps.day ?? 1
        let first = cal.date(from: DateComponents(year: comps.year, month: comps.month, day: 1)) ?? now
        let todayNum = CourseDate.dayNumber(CourseDate.today())
        let days = Array(1...todayN)
        let count = days.filter { played.contains(todayNum - (todayN - $0)) }.count
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(first.formatted(.dateTime.month(.wide))).font(.system(size: 17, weight: .black, design: .rounded))
                Spacer()
                Text("\(count) day\(count == 1 ? "" : "s") played").font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(days, id: \.self) { d in
                    let on = played.contains(todayNum - (todayN - d))
                    let isToday = d == todayN
                    Text("\(d)")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .lineLimit(1).fixedSize()
                        .foregroundStyle(on || isToday ? Ink.ink : Ink.muted)
                        .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                        .background(on ? Ink.yellow : isToday ? Color(hex: "#fff1b8") : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(on || isToday ? Ink.ink : Color(hex: "#d9ccb2"), lineWidth: 2))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) days played this month")
    }
}

/// Behind the cog: sound, vibration, the daily reminder and restarting a round.
struct SettingsView: View {
    let game: Game
    let onRestart: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var soundOn = Sound.enabled
    @State private var hapticsOn = Haptics.enabled
    @State private var check = EngineCheck.Result.idle
    @State private var showOffer = false
    @State private var redeeming = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Sound", isOn: Binding(get: { soundOn }, set: { soundOn = $0; Sound.enabled = $0 }))
                    Toggle("Vibration", isOn: Binding(get: { hapticsOn }, set: { hapticsOn = $0; Haptics.enabled = $0 }))
                } footer: {
                    Text("Sounds are quiet and also follow your phone's silent switch.")
                }
                if Leaderboard.shared.enabled {
                    Section {
                        if let me = Leaderboard.shared.player {
                            NavigationLink { NicknameView(current: me.name) } label: {
                                LabeledContent("Nickname", value: me.name)
                            }
                        } else {
                            Text("No nickname yet. You'll pick one when you open the leaderboard.")
                                .font(.system(size: 14, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("Leaderboard")
                    } footer: {
                        if Leaderboard.shared.player != nil { Text("Friends see the new name straight away.") }
                    }
                }
                if Leaderboard.shared.player != nil {
                    Section {
                        Toggle("Challenge alerts", isOn: Bindable(Push.shared).enabled)
                        if Push.shared.enabled && Push.shared.denied {
                            Text("Notifications are off for Dimple. Turn them on in the iPhone's Settings app.")
                                .font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                        }
                    } footer: {
                        Text("When a friend challenges you, when time is running out, and who won.")
                    }
                }
                if Store.selling {
                Section {
                    if Store.shared.ownsAllWorlds {
                        LabeledContent("All Worlds", value: "Unlocked")
                    } else {
                        Button("Unlock all worlds · \(Store.shared.price)") { showOffer = true }
                    }
                    Button(Store.shared.busy ? "Checking…" : "Restore Purchases") {
                        Task { await Store.shared.restore() }
                    }
                    .disabled(Store.shared.busy)
                    if !Store.shared.ownsAllWorlds {
                        Button("Redeem a code") { redeeming = true }
                    }
                    if let p = Store.shared.problem {
                        Text(p).font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Purchases")
                } footer: {
                    Text("Bought Dimple's worlds before, or on another iPhone? Restore Purchases brings them back.")
                }
                }
                Section("Daily reminder") {
                    Toggle("Remind me when the new course is ready", isOn: Bindable(Reminders.shared).enabled)
                    if Reminders.shared.enabled {
                        DatePicker("Time", selection: Bindable(Reminders.shared).time, displayedComponents: .hourAndMinute)
                    }
                    if Reminders.shared.denied {
                        Text("Notifications are off for Dimple. Turn them on in the iPhone's Settings app.")
                            .font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button("Replay the intro") {
                        Onboarding.shared.replay()
                        dismiss()
                        onRestart()
                    }
                } footer: {
                    Text("Your name, your golfer and the practice hole with tips. Today's round stays just as it is.")
                }
                // Today's course is one go a day, so only practice worlds can be restarted.
                if game.worldID != "daily" && !game.tutorial {
                    Section {
                        Button(role: .destructive) {
                            game.newRound()
                            dismiss()
                            onRestart()
                        } label: {
                            Text("Start this round again")
                        }
                    } footer: {
                        Text("\(game.course.real?.name ?? game.course.theme.name) · thru \(game.cards.count)")
                    }
                }
                #if DEBUG
                Section {
                    Button("Check the physics on this phone") {
                        check = .running
                        Task { check = await EngineCheck.run() }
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
                }
                #endif
                Section {
                } footer: {
                    Text("Dimple \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                        .frame(maxWidth: .infinity)
                }
            }
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .scrollContentBackground(.hidden)
            .background(Ink.cream.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.bold) } }
            .sheet(isPresented: $showOffer) { AllWorldsView() }
            .redeemCode(isPresented: $redeeming)
            .onAppear { Store.shared.problem = nil }
        }
        .tint(Ink.ink)
        .preferredColorScheme(.light)
    }
}

/// Change your leaderboard nickname (1 to 16 characters, same rule as the server).
struct NicknameView: View {
    let current: String
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var saving = false
    @State private var error: String?
    @FocusState private var focused: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool { !trimmed.isEmpty && trimmed.count <= 16 && trimmed != current }

    var body: some View {
        Form {
            Section {
                TextField("Nickname", text: $name)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($focused)
                    .onSubmit { if valid { save() } }
                    .onChange(of: name) { _, v in if v.count > 16 { name = String(v.prefix(16)) } }
            } footer: {
                if let error { Text(error).foregroundStyle(.red) } else { Text("Up to 16 letters. This is how friends see you.") }
            }
            Section {
                Button {
                    save()
                } label: {
                    HStack {
                        Text(saving ? "Saving…" : "Save").fontWeight(.heavy)
                        if saving { Spacer(); ProgressView() }
                    }
                }
                .disabled(!valid || saving)
            }
        }
        .font(.system(size: 16, weight: .semibold, design: .rounded))
        .scrollContentBackground(.hidden)
        .background(Ink.cream.ignoresSafeArea())
        .navigationTitle("Nickname")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { name = current; focused = true }
    }

    private func save() {
        saving = true
        error = nil
        Task {
            let ok = await Leaderboard.shared.rename(trimmed)
            saving = false
            if ok { dismiss() } else { error = Leaderboard.shared.lastError ?? "Couldn't save. Try again in a moment." }
        }
    }
}

/// The step between tapping a practice course and teeing off: pick the wind, how firm the
/// greens are, and rain. Starts with the last choice. The daily course and challenges never
/// come here: they always play standard, the same for everyone.
struct RoundSetupView: View {
    let game: Game
    let world: String
    let onPlay: () -> Void

    /// The holes picked on a real 18-hole course (nil: as the world id says).
    @State private var nine: RealNine?
    private var real: RealCourse? { RealCourses.byID(world).map { rc in nine.map { rc.playing($0) } ?? rc } }
    /// What Tee off plays: the world, with the picked holes on a real course.
    private var playID: String { real?.worldID ?? world }
    private var theme: Theme { real?.themeValue ?? Themes.byID(world) ?? Themes.all[0] }
    private var name: String { real?.name ?? theme.name }
    private var blurb: String {
        real.map { "\($0.city) · par \($0.par) · \($0.realYards.formatted()) real yards" } ?? theme.blurb
    }

    var body: some View {
        let c = game.practiceConditions
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VStack(spacing: 0) {
                    CourseArt(theme: theme)
                        .frame(height: 92)
                        .overlay(alignment: .bottom) { Rectangle().fill(Ink.ink).frame(height: 3) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(.system(size: 22, weight: .black, design: .rounded))
                        Text(blurb).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                            .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                }
                .clay()

                if let rc = real, rc.hasEighteen {
                    ConditionRow(title: "Holes", options: RealNine.allCases, current: nine ?? rc.nine,
                                 note: Self.note(rc.playing(nine ?? rc.nine))) { nine = $0 }
                }
                HStack(alignment: .firstTextBaseline) {
                    Text("Conditions").font(.system(size: 21, weight: .black, design: .rounded))
                    Spacer()
                    if !c.isStandard {
                        Button("Reset") { game.practiceConditions = .standard; Haptics.tick() }
                            .font(.system(size: 15, weight: .heavy, design: .rounded)).foregroundStyle(Ink.muted)
                    }
                }
                .padding(.horizontal, 4)

                ConditionRow(title: "Wind", options: Conditions.Wind.allCases, current: c.wind,
                             note: Self.note(c.wind)) { game.practiceConditions.wind = $0 }
                ConditionRow(title: "Greens", options: Conditions.Greens.allCases, current: c.greens,
                             note: Self.note(c.greens)) { game.practiceConditions.greens = $0 }
                ConditionRow(title: "Rain", options: [false, true], current: c.rain,
                             note: c.rain ? "Wet ground: the ball bounces and rolls a lot less." : "Dry ground.") { game.practiceConditions.rain = $0 }


            }
            .padding(16).padding(.bottom, 12)
        }
        .safeAreaInset(edge: .bottom) {
          VStack(spacing: 6) {
            Text(c.isStandard
                 ? "Standard conditions: this round can set a best score."
                 : "Changed conditions: this round won't count for best scores.")
                .font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(Ink.ink.opacity(0.75))
                .multilineTextAlignment(.center)
            Button {
                Haptics.tick()
                game.playWorld(playID)
                onPlay()
            } label: {
                Label("Tee off", systemImage: "figure.golf")
                    .font(.system(size: 20, weight: .black, design: .rounded))
                    .foregroundStyle(Ink.ink)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .clay(Ink.yellow, radius: 18)
            }
            .buttonStyle(.plain)
          }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
            .background(Ink.cream.opacity(0.96).ignoresSafeArea())
        }
        .foregroundStyle(Ink.ink)
        .background(Ink.cream.ignoresSafeArea())
        .navigationTitle("Round setup")
        .navigationBarTitleDisplayMode(.inline)
    }

    static func note(_ rc: RealCourse) -> String {
        "Holes \(rc.holes.first?.number ?? 1)-\(rc.holes.last?.number ?? 9) · par \(rc.par) · \(rc.realYards.formatted()) real yards"
    }

    static func note(_ w: Conditions.Wind) -> String {
        switch w {
        case .calm: "No wind at all."
        case .normal: "Each hole's usual breeze, like the daily course."
        case .strong: "About twice as strong. Every hole has some."
        case .wild: "Gusty and big. Aim well off the flag."
        }
    }

    static func note(_ g: Conditions.Greens) -> String {
        switch g {
        case .soft: "The ball stops quickly on the green."
        case .normal: "The usual bounce and roll."
        case .firm: "Bouncy and quick. Land short and let it run."
        }
    }
}

/// One condition (wind, greens or rain): a row of choices with a line saying what the pick does.
struct ConditionRow<T: Hashable>: View {
    let title: String
    let options: [T]
    let current: T
    let note: String
    let set: (T) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 16, weight: .heavy, design: .rounded))
            HStack(spacing: 8) {
                ForEach(options, id: \.self) { o in
                    Button { set(o); Haptics.tick() } label: {
                        Text(Self.label(o))
                            .font(.system(size: 15, weight: .black, design: .rounded))
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(o == current ? Ink.yellow : Color.white, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Ink.ink, lineWidth: o == current ? 2.5 : 1.2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title) \(Self.label(o))")
                    .accessibilityAddTraits(o == current ? .isSelected : [])
                }
            }
            Text(note).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Ink.ink)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .clay()
    }

    static func label(_ v: T) -> String {
        if let b = v as? Bool { return b ? "On" : "Off" }
        if let n = v as? RealNine { return n.label }
        return "\(v)".capitalized
    }
}

/// Which course's hole maps to show: "daily" or a world / real course id.
struct MapTarget: Identifiable {
    let id: String

    @MainActor static func title(_ id: String, today: Course? = nil) -> String {
        if let rc = RealCourses.byID(id) { return rc.name }
        if id == "daily" { return "Today · " + (today ?? Game.makeCourse("daily")).theme.name }
        return Themes.byID(id)?.name ?? "Course"
    }
}

/// A little round map button that sits on a course's picture and opens its hole maps.
struct MapButton: View {
    var label = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "map.fill").font(.system(size: 14, weight: .black))
                if label { Text("Holes").font(.system(size: 14, weight: .heavy, design: .rounded)) }
            }
            .foregroundStyle(Ink.ink)
            .padding(.horizontal, label ? 12 : 0)
            .frame(minWidth: 36, minHeight: 36)
            .background(Capsule().fill(.white))
            .overlay(Capsule().stroke(Ink.ink, lineWidth: 2.5))
            .padding(8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("See the holes")
    }
}
