import AppKit
import SwiftUI

/// Native "Reconnecting…" windows, one per session, shown while FreeRDP retries a dropped connection.
/// They float above the session even when it is in its own full-screen Space.
@MainActor
final class ReconnectPanels {
    private unowned let manager: SessionManager
    private var panels: [UUID: NSPanel] = [:]

    init(manager: SessionManager) {
        self.manager = manager
    }

    func show(_ id: UUID) {
        guard panels[id] == nil else { return }
        let view = ReconnectView(id: id, onCancel: { [weak self] in
            self?.manager.disconnect(id)
            self?.hide(id)
        })
        .environmentObject(manager)

        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 150),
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
        host.frame = panel.contentRect(forFrameRect: panel.frame)
        panel.contentView = host
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.midX - 180, y: f.midY - 75))
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
        panels[id] = panel
    }

    func hide(_ id: UUID) {
        guard let panel = panels.removeValue(forKey: id) else { return }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; panel.animator().alphaValue = 0 },
                                             completionHandler: { panel.orderOut(nil) })
    }
}

private struct ReconnectView: View {
    let id: UUID
    let onCancel: () -> Void
    @EnvironmentObject private var sessions: SessionManager

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle().fill(Color.accentColor.opacity(0.15)).frame(width: 44, height: 44)
                ProgressView().controlSize(.regular)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Reconnecting to \(sessions.name(of: id))…")
                    .font(.headline)
                    .lineLimit(1)
                detail
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 6)
                HStack {
                    Spacer()
                    Button("Cancel", action: onCancel)
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(18)
        .frame(width: 360, height: 150)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.08)))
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
            Text("The connection dropped.")
        }
    }
}
