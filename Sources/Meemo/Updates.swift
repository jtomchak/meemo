import AppKit
import Observation
import os
import Sparkle

private let log = Logger(subsystem: "com.meemo.emoji", category: "updates")

/// Sparkle auto-updates. The feed (`SUFeedURL`) and EdDSA public key
/// (`SUPublicEDKey`) live in Info.plist; the appcast is published on the
/// GitHub Pages site and every enclosure is EdDSA-signed by `release.sh`.
///
/// Meemo is a menu bar (LSUIElement) app, so scheduled update alerts open
/// behind other apps. "Gentle reminders" surface them in the menu instead:
/// the menu shows "Install Update x.y.z…" until the user deals with it.
@MainActor
@Observable
final class Updates: NSObject {
    /// Version string of a scheduled update the user hasn't looked at yet.
    private(set) var pendingVersion: String?

    @ObservationIgnored private var controller: SPUStandardUpdaterController!

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self
        )
    }

    var updater: SPUUpdater { controller.updater }

    var canCheckForUpdates: Bool { controller.updater.canCheckForUpdates }

    var automaticallyChecks: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }
}

extension Updates: @preconcurrency SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        log.info("update \(update.displayVersionString, privacy: .public) found (userInitiated=\(state.userInitiated, privacy: .public))")
        guard !state.userInitiated else { return }
        pendingVersion = update.displayVersionString
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        pendingVersion = nil
    }

    func standardUserDriverWillFinishUpdateSession() {
        pendingVersion = nil
    }
}
