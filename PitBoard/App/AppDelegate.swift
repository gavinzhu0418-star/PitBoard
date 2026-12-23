import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let paddock = Paddock()
    private let login = LoginSwitch()
    private var statusItem: StatusItem?
    private(set) var panel: Panel?

    private static let welcomedKey = "welcomed"

    func applicationDidFinishLaunching(_ notification: Notification) {
        quitOtherCopies()
        // Without a window open, macOS might take PitBoard for an app that nobody is using.
        ProcessInfo.processInfo.disableAutomaticTermination("PitBoard lives in the menu bar")

        let commands = PanelCommands(toggleLogin: { [weak self] in self?.toggleLogin() }, quit: { NSApp.terminate(nil) })
        let panel = Panel(paddock: paddock, login: login, commands: commands)
        self.panel = panel
        statusItem = StatusItem(paddock: paddock, open: { panel.toggle(from: $0) })

        Task {
            await LoginItem.update()
            login.refresh()
        }
        paddock.sync()
        Track.prepareAll()

        // The very first time, show where PitBoard lives.
        if !UserDefaults.standard.bool(forKey: Self.welcomedKey) {
            UserDefaults.standard.set(true, forKey: Self.welcomedKey)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.openPanel() }
        }
    }

    /// Opened again from the Finder or Launchpad while it is running
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openPanel()
        return false
    }

    private func openPanel() {
        if panel?.isOpen == false { statusItem?.press() }
    }

    /// Two copies would put two logos in the menu bar. The one opened last stays.
    private func quitOtherCopies() {
        guard let identifier = Bundle.main.bundleIdentifier else { return }
        for other in NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
        where other != NSRunningApplication.current {
            other.terminate()
        }
    }

    private func toggleLogin() {
        login.toggle { [weak self] problem in
            self?.panel?.close(animated: false)
            let alert = NSAlert()
            alert.messageText = "Couldn't change Launch at Login"
            alert.informativeText = problem + "\nYou can add PitBoard in System Settings → General → Login Items."
            NSApp.activate()
            alert.runModal()
        }
    }
}
