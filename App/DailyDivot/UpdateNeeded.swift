import StoreKit
import SwiftUI

/// Covers today's course and challenges when this build is too old to post scores (the server's
/// MIN_BUILD is newer). Practice worlds still play: "Practice instead" opens the clubhouse.
struct UpdateNeededView: View {
    var onPractice: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var source = InstallSource.unknown

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "arrow.down.app.fill")
                    .font(.system(size: 52, weight: .bold))
                    .foregroundStyle(Color(hex: "#3a86ff"))
                Text("Time to update Dimple")
                    .font(.system(size: 26, weight: .black, design: .rounded))
                    .multilineTextAlignment(.center)
                Text("Today's course changed in the new version, so this one can't post scores. Update \(source.whereTo), then come back. Your rounds and badges stay.")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(Ink.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    openURL(source.updateURL)
                } label: {
                    Text(source.buttonTitle).font(.system(size: 20, weight: .black, design: .rounded))
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .clay(Ink.yellow, radius: 16)
                }
                .buttonStyle(.plain)
                Button(action: onPractice) {
                    Text("Practice instead").font(.system(size: 17, weight: .heavy, design: .rounded))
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
        .task { source = await InstallSource.current() }
    }
}

/// Where this copy of the app came from, so "Update" opens the place that has the new build.
enum InstallSource: Equatable {
    /// From the App Store; `id` is the app's App Store ID when StoreKit knows it.
    case appStore(id: UInt64?)
    case testFlight
    /// Not known (StoreKit couldn't say): the App Store is the likeliest home.
    case unknown

    /// Asks StoreKit. TestFlight installs report the sandbox environment; App Store installs report
    /// production and carry the app's App Store ID. The transaction isn't checked for tampering: it only
    /// picks which store to open.
    static func current() async -> InstallSource {
        guard let result = try? await AppTransaction.shared else { return .unknown }
        let t = result.unsafePayloadValue
        switch t.environment {
        case .sandbox: return .testFlight
        case .production: return .appStore(id: t.appID)
        default: return .unknown   // .xcode: a build run from Xcode, which is never asked to update
        }
    }

    var whereTo: String { self == .testFlight ? "in TestFlight" : "in the App Store" }
    var buttonTitle: String { self == .testFlight ? "Open TestFlight" : "Open the App Store" }

    var updateURL: URL {
        switch self {
        case .testFlight:
            // TestFlight's own link scheme; opens the TestFlight app on its list of apps.
            return URL(string: "itms-beta://")!
        case .appStore(let id?):
            return URL(string: "https://apps.apple.com/app/id\(id)")!
        case .appStore(nil), .unknown:
            // The App Store app itself; its Updates list has Dimple.
            return URL(string: "itms-apps://apps.apple.com/")!
        }
    }
}
