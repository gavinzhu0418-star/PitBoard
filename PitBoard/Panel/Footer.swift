import Observation
import SwiftUI

/// The switch for launching at login, as the menus show it
@MainActor
@Observable
final class LoginSwitch {
    private(set) var isOn = LoginItem.isOn

    /// It may have been changed in System Settings.
    func refresh() {
        if isOn != LoginItem.isOn { isOn = LoginItem.isOn }
    }

    func toggle(problem: @escaping (String) -> Void) {
        Task {
            // Turned off in System Settings, it can only be turned on again there.
            if !isOn, LoginItem.isBlocked { return LoginItem.openSystemSettings() }
            do {
                try await LoginItem.set(!isOn)
                if LoginItem.isWanted, LoginItem.isBlocked { LoginItem.openSystemSettings() }
            } catch {
                problem(error.localizedDescription)
            }
            refresh()
        }
    }
}

/// When the data was last refreshed, and everything PitBoard can be told
struct Footer: View {
    let paddock: Paddock
    let hero: HeroState
    let login: LoginSwitch
    let toggleLogin: () -> Void
    let quit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: paddock.sync) {
                HStack(spacing: 5) {
                    SyncIcon(isTurning: paddock.isSyncing)
                    Text(status).monospacedDigit()
                }
            }
            .help("Refresh now (⌘R)")
            .accessibilityLabel("Refresh now")
            .accessibilityValue(status)
            Spacer(minLength: 0)
            Menu {
                Picker("Car", selection: Binding(get: { hero.car }, set: { hero.car = $0 })) {
                    ForEach(TeamCar.allCases, id: \.self) { Text($0.name) }
                }
                .pickerStyle(.menu)
                Divider()
                Toggle("Launch at Login", isOn: Binding(get: { login.isOn }, set: { _ in toggleLogin() }))
                Button("Refresh Now", action: paddock.sync).keyboardShortcut("r")
                Divider()
                Button("Quit PitBoard", action: quit).keyboardShortcut("q")
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold))
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More")
            .accessibilityLabel("More")
        }
        .buttonStyle(FooterStyle())
        .font(.system(size: 11, weight: .medium))
        .lineLimit(1)
        .padding(.horizontal, 2)
        .frame(width: PanelStyle.stageSize.width, height: PanelStyle.footerHeight)
    }

    private var status: String {
        if paddock.isSyncing { return "Refreshing…" }
        if let error = paddock.syncError { return "Couldn't refresh: \(error)" }
        guard let time = paddock.fetchedAt else { return "Refresh" }
        return Calendar.current.isDateInToday(time) ? "Updated \(Formats.clock.string(from: time))"
            : "Updated \(Formats.day.string(from: time)), \(Formats.clock.string(from: time))"
    }
}

private struct SyncIcon: View {
    let isTurning: Bool
    @State private var turns = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "arrow.clockwise")
            .font(.system(size: 10, weight: .bold))
            .rotationEffect(.degrees(turns * 360))
            .onChange(of: isTurning, initial: true) { _, isTurning in
                guard !reduceMotion else { return }
                if isTurning {
                    withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { turns += 1 }
                } else {
                    // Back to where it was, instead of stopping anywhere
                    withAnimation(.easeOut(duration: 0.3)) { turns = 0 }
                }
            }
    }
}

private struct FooterStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        Hovering { isHovered in
            configuration.label
                .foregroundStyle(isHovered || isPressed ? .strong : .soft)
                .padding(.horizontal, 8)
                .frame(minWidth: 26, minHeight: 22)
                .background(.primary.opacity(isPressed ? 0.16 : isHovered ? 0.08 : 0), in: .rect(cornerRadius: 7))
                .contentShape(.rect)
        }
    }
}
