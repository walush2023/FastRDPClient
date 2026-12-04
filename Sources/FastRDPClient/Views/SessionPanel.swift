import AppKit
import SwiftUI

/// Native progress windows, one per session: "Connecting…" while a session starts and
/// "Reconnecting…" while FreeRDP retries a dropped connection. They replace FreeRDP's own SDL
/// dialogs and float above the session even when it is in its own full-screen Space.
@MainActor
final class SessionPanels {
    private unowned let manager: SessionManager
    private var panels: [UUID: NSPanel] = [:]
    private var pending: Set<UUID> = []

    /// Connections that finish within this time never show the "Connecting…" window.
    private let connectingDelay: TimeInterval = 0.4

    init(manager: SessionManager) {
        self.manager = manager
    }

    /// Shows or hides the window for `id` to match its current state.
    func sync(_ id: UUID) {
        switch manager.states[id] {
        case .reconnecting:
            pending.remove(id)
            show(id)
        case .connecting:
            guard panels[id] == nil, !pending.contains(id) else { return }
            pending.insert(id)
            DispatchQueue.main.asyncAfter(deadline: .now() + connectingDelay) { [weak self] in
                guard let self, self.pending.remove(id) != nil else { return }
                if self.manager.states[id] == .connecting { self.show(id) }
            }
        default:
            pending.remove(id)
            hide(id)
        }
    }

    private func show(_ id: UUID) {
        guard panels[id] == nil else { return }
        let size = NSSize(width: 380, height: 132)
        let view = SessionProgressView(id: id, onCancel: { [weak self] in
            self?.manager.disconnect(id)
        })
        .environmentObject(manager)

        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
                            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false

        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            // Stack panels of several sessions instead of drawing them on top of each other.
            let offset = CGFloat(panels.count) * (size.height + 12)
            panel.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.midY - size.height / 2 - offset))
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
        panels[id] = panel
    }

    private func hide(_ id: UUID) {
        guard let panel = panels.removeValue(forKey: id) else { return }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; panel.animator().alphaValue = 0 },
                                             completionHandler: { panel.orderOut(nil) })
    }
}

private struct SessionProgressView: View {
    let id: UUID
    let onCancel: () -> Void
    @EnvironmentObject private var sessions: SessionManager

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle().fill(tint.opacity(0.15)).frame(width: 44, height: 44)
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(tint)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    ProgressView().controlSize(.small)
                }
                detail
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                HStack {
                    Spacer()
                    Button("Cancel", action: onCancel)
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(18)
        .frame(width: 380, height: 132)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.08)))
    }

    private var isReconnecting: Bool {
        if case .reconnecting = sessions.states[id] { return true }
        return false
    }

    private var tint: Color { isReconnecting ? .orange : .accentColor }
    private var symbol: String { isReconnecting ? "wifi.exclamationmark" : "desktopcomputer" }

    private var title: String {
        let name = sessions.name(of: id)
        return isReconnecting ? String(localized: "Reconnecting to \(name)…")
                              : String(localized: "Connecting to \(name)…")
    }

    @ViewBuilder private var detail: some View {
        if case .reconnecting(let attempt, let max, let nextTry) = sessions.states[id] {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let wait = Int(ceil(nextTry.timeIntervalSince(context.date)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("The connection dropped. Attempt \(attempt) of \(max).")
                    if wait > 0 {
                        Text("Trying again in \(wait) s")
                    } else {
                        Text("Connecting…")
                    }
                }
            }
        } else {
            Text("Setting up the remote session. This can take a moment the first time you sign in.")
        }
    }
}
