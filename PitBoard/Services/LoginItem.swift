import Foundation
import os
import ServiceManagement

private let logger = Logger(subsystem: "local.pitboard", category: "LoginItem")

/// Opens PitBoard when the user logs in.
enum LoginItem {
    private static let wishKey = "launchAtLogin"
    private static let copyKey = "loginItemCopy"

    /// On from the first launch, until it is turned off in the menu.
    static var isWanted: Bool {
        UserDefaults.standard.object(forKey: wishKey) as? Bool ?? true
    }

    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// The copy of PitBoard that opens at login
    static var copy: String? { UserDefaults.standard.string(forKey: copyKey) }

    /// Turned off in System Settings, which PitBoard must not override
    static var isBlocked: Bool { SMAppService.mainApp.status == .requiresApproval }

    /// Brings the login item in line with the wish. Called at every launch: macOS drops the item when the app is
    /// replaced by a new build, and keeps opening the old place when the app was moved.
    static func update() async {
        guard isInstalled else { return }
        do {
            try await apply()
            logger.notice("Launch at login: \(isOn ? "on" : "off", privacy: .public)")
        } catch {
            logger.error("Launch at login not updated: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// From the menu. Throws when macOS refuses.
    static func set(_ isWanted: Bool) async throws {
        UserDefaults.standard.set(isWanted, forKey: wishKey)
        try await apply()
    }

    private static func apply() async throws {
        let item = SMAppService.mainApp
        let defaults = UserDefaults.standard
        let copy = Bundle.main.bundlePath
        if isWanted {
            guard item.status != .requiresApproval else { return }
            if item.status == .enabled, self.copy != copy { try await item.unregister() }
            if item.status != .enabled { try item.register() }
            defaults.set(copy, forKey: copyKey)
        } else {
            if item.status == .enabled { try await item.unregister() }
            defaults.removeObject(forKey: copyKey)
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// A copy that Xcode runs must not take the place of the installed app at login.
    private static var isInstalled: Bool {
        let folder = Bundle.main.bundleURL.deletingLastPathComponent().standardizedFileURL
        return FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
            .contains { folder.path.hasPrefix($0.standardizedFileURL.path) }
    }
}
