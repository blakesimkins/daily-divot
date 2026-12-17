import Foundation

/// Playing conditions for practice rounds: wind strength, green firmness and rain.
/// The daily course and friend challenges always use `.standard`, so they stay fair and
/// match the server's replay exactly (every multiplier is 1).
public struct Conditions: Codable, Equatable, Sendable {
    public enum Wind: String, Codable, CaseIterable, Sendable { case calm, normal, strong, wild }
    public enum Greens: String, Codable, CaseIterable, Sendable { case soft, normal, firm }

    public var wind: Wind = .normal
    public var greens: Greens = .normal
    public var rain = false

    public init(wind: Wind = .normal, greens: Greens = .normal, rain: Bool = false) {
        self.wind = wind; self.greens = greens; self.rain = rain
    }

    public static let standard = Conditions()
    public var isStandard: Bool { self == .standard }

    var windScale: Double {
        switch wind { case .calm: 0; case .normal: 1; case .strong: 1.8; case .wild: 2.6 }
    }

    func bounce(_ s: Surface) -> Double {
        var e = s.bounce
        if s == .green { e *= greens == .soft ? 0.6 : greens == .firm ? 1.45 : 1 }
        if rain { e *= 0.55 }
        return e
    }

    func friction(_ s: Surface) -> Double {
        var mu = s.friction
        if s == .green { mu *= greens == .soft ? 1.25 : greens == .firm ? 0.78 : 1 }
        if rain { mu *= 1.3 }
        return mu
    }
}

extension Hole {
    /// Sets this hole's conditions. Wind keeps its direction and scales its strength.
    public func apply(_ c: Conditions) {
        if baseWind == nil { baseWind = wind }
        let w = baseWind!
        conditions = c
        wind = (w.x * c.windScale, w.z * c.windScale)
    }
}
