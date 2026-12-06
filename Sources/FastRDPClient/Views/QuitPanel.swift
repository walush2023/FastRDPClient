import AppKit
import SwiftUI

/// "Quit and disconnect N sessions?", asked in a floating panel instead of an `NSAlert`.
///
/// Sessions usually run full screen, in their own Space. An alert belongs to the app's own Space, so it
/// opened out of sight and the session looked frozen until the user went looking for it. A
/// non-activating panel, like the Connecting and Reconnecting windows, shows on top of whatever the
/// user is looking at, full-screen sessions included.
@MainActor
final class QuitPanel {
    private var panel: NSPanel?
    private var onAnswer: ((Bool) -> Void)?

    var isShown: Bool { panel != nil }

    func ask(sessionCount: Int, onAnswer: @escaping (Bool) -> Void) {
        if let panel {
            panel.makeKeyAndOrderFront(nil)
            return
        }
        self.onAnswer = onAnswer
        let view = QuitQuestionView(sessionCount: sessionCount,
                                    onQuit: { [weak self] in self?.answer(true) },
                                    onCancel: { [weak self] in self?.answer(false) })
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize

        let panel = KeyPanel(contentRect: NSRect(origin: .zero, size: size),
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
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host

        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.midY - size.height / 2 + f.height / 8))
        }
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)   // key without activating the app, so Return and Esc work
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 1 }
        self.panel = panel
    }

    /// Closes the question as if Cancel was chosen.
    func cancel() { answer(false) }

    private func answer(_ quit: Bool) {
        guard let panel else { return }
        self.panel = nil
        panel.orderOut(nil)
        let done = onAnswer
        onAnswer = nil
        done?(quit)
    }
}

/// A borderless panel can't become key by default; this one can, so its buttons take Return and Esc.
private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private struct QuitQuestionView: View {
    let sessionCount: Int
    let onQuit: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 56, height: 56)
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text("You stay signed in on the remote PCs; connect again to pick up where you left off.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            // Side by side when both labels fit, stacked (like a macOS alert) when a language needs more room.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    cancelButton
                    quitButton
                }
                VStack(spacing: 8) {
                    quitButton
                    cancelButton
                }
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 300)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.08)))
    }

    private var cancelButton: some View {
        Button(action: onCancel) {
            Text("Cancel").lineLimit(1).fixedSize().frame(maxWidth: .infinity)
        }
        .keyboardShortcut(.cancelAction)
        .controlSize(.large)
    }

    private var quitButton: some View {
        Button(action: onQuit) {
            Text("Disconnect and Quit").lineLimit(1).fixedSize().frame(maxWidth: .infinity)
        }
        .keyboardShortcut(.defaultAction)
        .controlSize(.large)
    }

    private var title: String {
        sessionCount == 1
            ? String(localized: "Quit Fast RDP Client and disconnect 1 session?")
            : String(localized: "Quit Fast RDP Client and disconnect \(sessionCount) sessions?")
    }
}
