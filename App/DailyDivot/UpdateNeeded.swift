import SwiftUI

/// Covers today's course and challenges when this build is too old to post scores (the server's
/// MIN_BUILD is newer). Practice worlds still play: "Practice instead" opens the clubhouse.
struct UpdateNeededView: View {
    var onPractice: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "arrow.down.app.fill")
                    .font(.system(size: 52, weight: .bold))
                    .foregroundStyle(Color(hex: "#3a86ff"))
                Text("Time to update Dimple")
                    .scaledFont(26, .black)
                    .multilineTextAlignment(.center)
                Text("Today's course changed in the new version, so this one can't post scores. Update in TestFlight, then come back. Your rounds and badges stay.")
                    .scaledFont(16, .semibold)
                    .foregroundStyle(Ink.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    // TestFlight's own link scheme; opens the TestFlight app on Dimple's page.
                    if let u = URL(string: "itms-beta://") { openURL(u) }
                } label: {
                    Text("Open TestFlight").scaledFont(20, .black)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .clay(Ink.yellow, radius: 16)
                }
                .buttonStyle(.plain)
                Button(action: onPractice) {
                    Text("Practice instead").scaledFont(17, .heavy)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(Ink.ink)
            .padding(24)
            .clay()
            .frame(maxWidth: 420)
            .padding(.horizontal, 24)
        }
    }
}
