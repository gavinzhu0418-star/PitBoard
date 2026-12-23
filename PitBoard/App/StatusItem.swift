import AppKit

/// PitBoard's place in the menu bar: the red logo of Formula 1
@MainActor
final class StatusItem: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let anchor: PanelAnchor
    private let paddock: Paddock
    private var timer: Timer?

    init(paddock: Paddock, open: @escaping (PanelAnchor) -> Void) {
        self.paddock = paddock
        anchor = PanelAnchor(item, open: open)
        super.init()
        item.button?.imagePosition = .imageOnly
        follow { [weak self] in self?.update() }
    }

    func press() { anchor.press() }

    private func update() {
        let now = Date()
        paddock.catchUp(now: now)
        let race = paddock.home.map { paddock.rounds[$0].race }
        item.button?.toolTip = race.map { "\($0.season) \($0.raceName)" } ?? "PitBoard"
        item.button?.setAccessibilityLabel(race.map { "PitBoard, \($0.raceName)" } ?? "PitBoard")
        // A picture of one's own (see README) comes first.
        item.button?.image = Bundle.main.image(forResource: "MenuIcon") ?? MenuBarLogo.image(of: paddock.seriesLogo)

        timer?.invalidate()
        timer = nil
        // After the race it is about the next one.
        guard let end = race?.finishedBy, end > now else { return }
        let timer = Timer(fire: end.addingTimeInterval(0.5), interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}

/// The logo, as high as there is room for in the menu bar
enum MenuBarLogo {
    private static let height: CGFloat = 13

    /// - Parameter logo: nil until it has been downloaded; a chequered flag takes its place
    static func image(of logo: CGImage?) -> NSImage? {
        guard let logo else {
            let flag = NSImage(systemSymbolName: "flag.checkered", accessibilityDescription: nil)
            flag?.isTemplate = true
            return flag
        }
        let size = CGSize(width: (height * CGFloat(logo.width) / CGFloat(logo.height)).rounded(), height: height)
        let image = NSImage(size: size)
        // One picture for every kind of display is sharper than one that is made smaller each time.
        for scale in 1...3 {
            let width = size.width * CGFloat(scale), height = size.height * CGFloat(scale)
            let picture = Art.canvas(Int(width), Int(height)) { context in
                // To the right of the 1, which leans by 45°, there is only the ®. It would be a speck at this size.
                let margin = height * 0.06
                context.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: width - height + margin, y: 0), CGPoint(x: width + margin, y: height), CGPoint(x: 0, y: height)])
                context.clip()
                context.draw(logo, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            guard let picture else { continue }
            let representation = NSBitmapImageRep(cgImage: picture)
            representation.size = size
            image.addRepresentation(representation)
        }
        return image
    }
}

/// Opens the panel when the menu bar item is pressed, and keeps the item highlighted for as long as the panel is open.
///
/// On macOS 27 a press on an item arrives as a session. The system highlights the item during the session and ends it when
/// the item is pressed again or another one is opened. It is up to the app to end it for a click anywhere else, or for Esc.
/// Older systems send the action of the button instead.
@MainActor
final class PanelAnchor: NSObject {
    private weak var item: NSStatusItem?
    private let open: (PanelAnchor) -> Void
    private var endSession: (() -> Void)?
    private weak var panel: Panel?
    /// When a session last began or ended, or the panel was closed
    private var lastChange = -TimeInterval.infinity

    /// - Parameter open: opens the panel, or closes it when it is open
    init(_ item: NSStatusItem, open: @escaping (PanelAnchor) -> Void) {
        self.item = item
        self.open = open
        super.init()
        item.button?.target = self
        item.button?.action = #selector(pressed)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        #if compiler(>=6.4)
        if #available(macOS 27.0, *) { item.expandedInterfaceDelegate = self }
        #endif
    }

    /// Where the item is on the screen
    var frame: CGRect? {
        guard let button = item?.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    /// As if the item had been pressed
    func press() { open(self) }

    func opened(_ panel: Panel) {
        self.panel = panel
        guard endSession == nil else { return }
        // The button drops its highlight when the mouse button goes up.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel != nil else { return }
            self.item?.button?.highlight(true)
        }
    }

    func closed() {
        lastChange = Self.now
        panel = nil
        item?.button?.highlight(false)
        let endSession = endSession
        self.endSession = nil
        endSession?()
    }

    private static var sendsSessions: Bool {
        #if compiler(>=6.4)
        if #available(macOS 27.0, *) { return true }
        #endif
        return false
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    @objc private func pressed() {
        guard Self.sendsSessions else { return open(self) }
        // The session that comes along with this opens or closes the panel. VoiceOver may press the button without one.
        let time = Self.now
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, self.lastChange < time - 0.2 else { return }
            self.open(self)
        }
    }
}

#if compiler(>=6.4)
@available(macOS 27.0, *)
extension PanelAnchor: @preconcurrency NSStatusItemExpandedInterfaceDelegate {
    func statusItem(_ statusItem: NSStatusItem, didBegin session: NSStatusItemExpandedInterfaceSession) {
        // The click that closed the panel a moment ago doesn't open it again.
        guard Self.now - lastChange > 0.2 else { return session.cancel() }
        lastChange = Self.now
        endSession = { session.cancel() }
        open(self)
        // Nothing opened, so there is nothing to highlight the item for.
        if panel == nil { closed() }
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        lastChange = Self.now
        endSession = nil
        panel?.close(animated: animated)
    }
}
#endif
