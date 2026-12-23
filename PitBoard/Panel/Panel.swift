import AppKit
import SwiftUI

/// The window under the menu bar item. Pressing the item again, clicking anywhere else or Esc closes it.
final class Panel: NSPanel {
    private let paddock: Paddock
    let hero: HeroView
    let stage = StageState()
    private let login: LoginSwitch
    private let surface = PanelSurface()
    private let lower: NSHostingView<PanelLower>
    private let commands: PanelCommands

    private weak var anchor: PanelAnchor?
    private var monitors: [Any] = []
    /// Goes up with every opening, so that the end of an old closing doesn't close a new panel
    private var generation = 0

    /// Open, and not on its way out
    private(set) var isOpen = false

    override var canBecomeKey: Bool { true }

    init(paddock: Paddock, login: LoginSwitch, commands: PanelCommands) {
        self.paddock = paddock
        self.login = login
        self.commands = commands
        hero = HeroView(paddock: paddock)
        lower = PanelHostingView(rootView: PanelLower(paddock: paddock, hero: hero.state, stage: stage, login: login, commands: commands, height: PanelStyle.stageSize.height))
        super.init(contentRect: CGRect(x: 0, y: 0, width: PanelStyle.width, height: PanelStyle.height).insetBy(dx: -PanelStyle.rim, dy: -PanelStyle.rim),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        title = "PitBoard"
        contentView = surface
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        animationBehavior = .none
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        // The app that is active stays active while the panel is open.
        allowsToolTipsWhenApplicationIsInactive = true

        lower.sizingOptions = []
        hero.setFrameOrigin(CGPoint(x: PanelStyle.rim + PanelStyle.padding, y: PanelStyle.rim + PanelStyle.padding))
        surface.addSubview(hero)
        surface.addSubview(lower)
        surface.scrolled = { [weak hero] in hero?.scrollWheel(with: $0) }
    }

    // MARK: - Opening and closing

    func toggle(from anchor: PanelAnchor) {
        isOpen ? close(animated: true) : open(from: anchor)
    }

    func open(from anchor: PanelAnchor) {
        guard !isOpen else { return }
        generation += 1
        isOpen = true
        self.anchor = anchor

        let item = anchor.frame ?? .zero
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: item.midX, y: item.midY)) } ?? NSScreen.main ?? NSScreen.screens[0]
        let place = Self.place(under: Self.visible(item, in: screen.visibleFrame), in: screen.visibleFrame)
        setFrame(place.insetBy(dx: -PanelStyle.rim, dy: -PanelStyle.rim), display: false)
        layOut()
        stage.reset()
        login.refresh()
        paddock.refreshIfNeeded()

        // The first layout is paid for while nothing is visible.
        alphaValue = 0
        makeKeyAndOrderFront(nil)
        hero.start()
        surface.layoutSubtreeIfNeeded()
        displayIfNeeded()
        fadeIn()
        addMonitors()
        anchor.opened(self)
    }

    func close(animated: Bool) {
        guard isOpen else { return }
        isOpen = false
        removeMonitors()
        anchor?.closed()
        anchor = nil

        let generation = generation
        fadeOut(animated: animated) { [weak self] in
            guard let self, self.generation == generation, !self.isOpen else { return }
            self.orderOut(nil)
            self.hero.stop()
            self.surface.layer?.opacity = 1
        }
    }

    /// An item that macOS has hidden, or hasn't placed yet, is somewhere else than in the menu bar. Then the panel opens
    /// in the upper right corner.
    static func visible(_ item: CGRect, in screen: CGRect) -> CGRect {
        let isInMenuBar = item.height > 4 && item.maxX > screen.minX && item.minX < screen.maxX && abs(item.minY - screen.maxY) < 60
        return isInMenuBar ? item : CGRect(x: screen.maxX, y: screen.maxY, width: 0, height: 0)
    }

    /// Level with the near side of the item, or as close to it as the screen allows; no higher than there is room for
    static func place(under item: CGRect, in visible: CGRect) -> CGRect {
        let margin = PanelStyle.screenMargin
        let top = min(item.minY, visible.maxY) - PanelStyle.menuBarGap
        let height = min(PanelStyle.height, top - visible.minY - margin).rounded(.down)
        let x = min(max(item.minX, visible.minX + margin), visible.maxX - PanelStyle.width - margin)
        return CGRect(x: x.rounded(), y: top - height, width: PanelStyle.width, height: height)
    }

    func layOut() {
        let below = PanelStyle.rim + PanelStyle.padding + PanelStyle.heroSize.height + PanelStyle.gap
        let room = frame.height - PanelStyle.rim - below
        lower.frame = CGRect(x: PanelStyle.rim + PanelStyle.padding, y: below, width: PanelStyle.stageSize.width, height: room)
        // On a very low screen the cards scroll.
        lower.rootView.height = min(PanelStyle.stageSize.height, room - PanelStyle.footerHeight)
    }

    private func fadeIn() {
        alphaValue = 1
        guard let layer = surface.layer else { return }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in self?.invalidateShadow() }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        let group = CAAnimationGroup()
        group.animations = [fade]
        if !Motion.isReduced {
            let slide = CABasicAnimation(keyPath: "transform.translation.y")
            slide.fromValue = PanelStyle.openingSlide
            slide.toValue = 0
            group.animations?.append(slide)
        }
        group.duration = PanelStyle.openingTime
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.removeAnimation(forKey: "close")
        layer.opacity = 1
        layer.add(group, forKey: "open")
        CATransaction.commit()
    }

    private func fadeOut(animated: Bool, completion: @escaping () -> Void) {
        guard animated, isVisible, let layer = surface.layer else { return completion() }
        CATransaction.begin()
        CATransaction.setCompletionBlock(completion)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = layer.presentation()?.opacity ?? 1
        fade.toValue = 0
        fade.duration = PanelStyle.closingTime
        fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
        layer.opacity = 0
        layer.add(fade, forKey: "close")
        CATransaction.commit()
    }

    // MARK: - What closes it

    private func addMonitors() {
        guard monitors.isEmpty else { return }
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in self?.close(animated: true) }) {
            monitors.append(monitor)
        }
        // Other windows of PitBoard don't reach the monitor above. The menu bar takes care of its own items.
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self] event in
            if let self, let window = event.window, window !== self, window.level.rawValue < NSWindow.Level.statusBar.rawValue {
                self.close(animated: true)
            }
            return event
        }) {
            monitors.append(monitor)
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(appActivated), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(surroundingsChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(surroundingsChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    private func removeMonitors() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.removeObserver(self, name: NSWorkspace.didActivateApplicationNotification, object: nil)
        workspace.removeObserver(self, name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func appActivated(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        guard app != NSRunningApplication.current else { return }
        close(animated: true)
    }

    @objc private func surroundingsChanged() { close(animated: false) }

    // MARK: - Keyboard

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, isOpen, handleKey(event) { return }
        super.sendEvent(event)
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers == .command {
            switch event.charactersIgnoringModifiers {
            case "w": close(animated: true)
            case "r": paddock.sync()
            case "q": commands.quit()
            default: return false
            }
            return true
        }
        guard modifiers.isEmpty else { return false }
        if event.keyCode == 53 {   // Esc goes back one step at a time
            if hero.escape() { return true }
            if stage.open != nil { stage.close() } else { close(animated: true) }
            return true
        }
        // With a button in focus (keyboard navigation), Space and Return belong to it.
        if firstResponder !== self, event.keyCode == 49 || event.keyCode == 36, !hero.state.isPlaying { return false }
        return hero.handleKey(event)
    }
}

/// What the menus can do
@MainActor
struct PanelCommands {
    let toggleLogin: () -> Void
    let quit: () -> Void
}

// MARK: - The surface

/// Glass in the shape of the panel, with everything else on top
private final class PanelSurface: NSView {
    var scrolled: (NSEvent) -> Void = { _ in }

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: PanelStyle.width + PanelStyle.rim * 2, height: PanelStyle.height + PanelStyle.rim * 2))
        wantsLayer = true
        // The glass is round, but the view is not. Without this the shadow of the window gets square corners.
        layer?.cornerRadius = PanelStyle.cornerRadius + PanelStyle.rim
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        // Behind the content instead of around it: inside of the glass, gray text loses its contrast.
        let glass = NSHostingView(rootView: PanelGlass())
        glass.sizingOptions = []
        glass.frame = bounds.insetBy(dx: PanelStyle.rim, dy: PanelStyle.rim)
        glass.autoresizingMask = [.width, .height]
        addSubview(glass)
    }

    required init?(coder: NSCoder) { nil }

    /// Swiping over the cards moves the rounds as well.
    override func scrollWheel(with event: NSEvent) { scrolled(event) }
}

/// The system's own glass with nothing over it, so that what is behind the panel shows through as it does in the panels of
/// macOS. How clear it is follows what is set in System Settings.
private struct PanelGlass: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private let shape = RoundedRectangle(cornerRadius: PanelStyle.cornerRadius, style: .continuous)

    var body: some View {
        ZStack {
            if reduceTransparency {
                shape.fill(Color(nsColor: .windowBackgroundColor))
            } else if #available(macOS 26.0, *) {
                Rectangle().fill(.clear).glassEffect(.regular, in: .rect(cornerRadius: PanelStyle.cornerRadius))
            } else {
                PanelMaterial()
            }
            if reduceTransparency || contrast == .increased {
                shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.6 : 0.2), lineWidth: 1)
            }
        }
        .ignoresSafeArea()
    }
}

/// What panels look like before macOS 26
private struct PanelMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// The first click counts, although another app is the active one.
private final class PanelHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Everything below the picture
struct PanelLower: View {
    let paddock: Paddock
    let hero: HeroState
    let stage: StageState
    let login: LoginSwitch
    let commands: PanelCommands
    /// For the cards; less than they need on a very low screen
    var height: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            if height < PanelStyle.stageSize.height {
                ScrollView(.vertical) { Stage(paddock: paddock, state: stage) }.frame(height: max(height, 0))
            } else {
                Stage(paddock: paddock, state: stage)
            }
            Footer(paddock: paddock, hero: hero, login: login, toggleLogin: commands.toggleLogin, quit: commands.quit)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .font(.system(size: 13))
        .foregroundStyle(.strong)
        .environment(\.logoShelf, paddock.logoShelf)
        .ignoresSafeArea()
    }
}
