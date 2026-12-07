// BlankScreen — the fallback for mode 0, used only when macOS cannot make the monitor a sharing display
// (see SharingDisplay). The monitor stays a separate (extended) screen but shows only a black page
// that says the MacBook is connected and nothing has been shared. Windows on the monitor stay where they are, hidden behind it.
// It is a plain AppKit window, so it needs no permission.

import AppKit

final class BlankScreen {
    private var window: NSWindow?

    var isActive: Bool { window != nil }

    init() {
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.screensChanged()
        }
    }

    func show() {
        guard let screen = WindowPresenter.externalScreen() else { NSSound.beep(); return }
        if window == nil {
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.backgroundColor = .black
            w.isOpaque = true
            w.hasShadow = false
            w.isReleasedWhenClosed = false
            // Above the monitor's menu bar and Dock, so the whole monitor is black.
            w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 1)
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

            let title = NSTextField(labelWithString: "Hooray! MacBook is connected.")
            title.font = .systemFont(ofSize: 34, weight: .semibold)
            title.textColor = NSColor(white: 1, alpha: 0.75)
            let detail = NSTextField(labelWithString: "Nothing has been shared.")
            detail.font = .systemFont(ofSize: 22, weight: .regular)
            detail.textColor = NSColor(white: 1, alpha: 0.45)
            let stack = NSStackView(views: [title, detail])
            stack.orientation = .vertical
            stack.alignment = .centerX
            stack.spacing = 12
            stack.translatesAutoresizingMaskIntoConstraints = false
            let view = NSView()
            view.wantsLayer = true
            view.layer?.backgroundColor = NSColor.black.cgColor
            view.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            ])
            w.contentView = view
            window = w
        }
        window?.setFrame(screen.frame, display: true)
        window?.orderFrontRegardless()
    }

    func hide() {
        window?.orderOut(nil)
        window = nil
    }

    private func screensChanged() {
        guard let window else { return }
        if let screen = WindowPresenter.externalScreen(), Displays.current() == .extend {
            window.setFrame(screen.frame, display: true)
        } else {
            hide() // monitor unplugged or switched to mirror
        }
    }
}
