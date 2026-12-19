import SwiftUI

/// The app's rounded type, scaled with the reader's Dynamic Type setting.
///
/// Screens were laid out with fixed point sizes (`.font(.system(size: 15, weight: .heavy, design: .rounded))`),
/// so text stayed the same size whatever the reader chose in Settings. `.scaledFont(15, .heavy)` looks the
/// same at the default text size and grows (or shrinks) with the setting, by as much as the nearest text
/// style does: body-sized text grows the most, big titles less, as in the system's own type.
///
/// The in-game HUD keeps fixed sizes (it sits over the course and is laid out tightly round it), and so do
/// icons in fixed-size frames. The app caps text at the first accessibility size (see DailyDivotApp).
private struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight
    private let design: Font.Design

    init(size: CGFloat, weight: Font.Weight, design: Font.Design) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: Self.style(for: size))
        self.weight = weight
        self.design = design
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight, design: design))
    }

    /// The text style whose default size is nearest, so the size scales the way that style does.
    static func style(for size: CGFloat) -> Font.TextStyle {
        switch size {
        case ..<11.5: .caption2      // 11
        case ..<12.5: .caption       // 12
        case ..<14: .footnote        // 13
        case ..<15.5: .subheadline   // 15
        case ..<16.5: .callout       // 16
        case ..<18.5: .body          // 17
        case ..<21: .title3          // 20
        case ..<25: .title2          // 22
        case ..<31: .title           // 28
        default: .largeTitle         // 34
        }
    }
}

extension View {
    /// The system font at `size` points (at the default text size), scaled with Dynamic Type.
    func scaledFont(_ size: CGFloat, _ weight: Font.Weight = .regular, design: Font.Design = .rounded) -> some View {
        modifier(ScaledFont(size: size, weight: weight, design: design))
    }
}
