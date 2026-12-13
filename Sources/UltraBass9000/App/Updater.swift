import Combine
import Sparkle
import SwiftUI

/// Owns Sparkle's updater for the lifetime of the app.
///
/// The updater only starts when the build carries an EdDSA public key. Local and CI builds have
/// none (see Config/Base.xcconfig), and a Sparkle updater started without one cannot verify
/// anything and complains at every launch. Those builds keep the menu item, disabled.
@MainActor
final class Updater: ObservableObject {
    @Published private(set) var canCheckForUpdates = false

    private let controller: SPUStandardUpdaterController

    static var isConfigured: Bool {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String
        return !(key ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    init() {
        controller = SPUStandardUpdaterController(startingUpdater: Self.isConfigured,
                                                  updaterDelegate: nil,
                                                  userDriverDelegate: nil)
        controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main)
            .assign(to: &$canCheckForUpdates)
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }
}

struct CheckForUpdatesCommand: View {
    @ObservedObject var updater: Updater

    var body: some View {
        Button("Check for Updates…", action: updater.checkForUpdates)
            .disabled(!updater.canCheckForUpdates)
    }
}
