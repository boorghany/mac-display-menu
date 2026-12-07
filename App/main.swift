// Mac Display Menu — press ⌘P anywhere to open a small window in the middle of the screen
// and pick how the external monitor is used. Uses only macOS's own APIs:
// CoreGraphics for display configuration and a Carbon global hotkey,
// so it needs no Accessibility, Input Monitoring or Screen Recording permission.

import AppKit
import Carbon.HIToolbox
import CoreGraphics
import ServiceManagement
import SwiftUI

// MARK: - Display configuration

enum Mode: Int, CaseIterable, Identifiable {
    case extend, mirrorBuiltin, mirrorExternal, singleWindow, blank
    var id: Int { rawValue }

    /// The key that picks the mode in the picker: 1–4, and 0 for the blank monitor.
    var key: Int { self == .blank ? 0 : rawValue + 1 }
    init?(key: Int) { self.init(rawValue: key == 0 ? Mode.blank.rawValue : key - 1) }

    var title: String {
        switch self {
        case .extend: return "Extend"
        case .mirrorBuiltin: return "Mirror for the MacBook"
        case .mirrorExternal: return "Mirror for the monitor"
        case .singleWindow: return "Extend one window"
        case .blank: return "Blank monitor"
        }
    }

    var subtitle: String {
        switch self {
        case .extend: return "Two separate screens"
        case .mirrorBuiltin: return "Same image, at the MacBook's resolution"
        case .mirrorExternal: return "Same image, at the monitor's resolution"
        case .singleWindow: return "Show only the window you pick on the monitor"
        case .blank: return "Black screen: nothing has been shared"
        }
    }

    var symbol: String {
        switch self {
        case .extend: return "rectangle.split.2x1"
        case .mirrorBuiltin: return "laptopcomputer"
        case .mirrorExternal: return "display"
        case .singleWindow: return "macwindow"
        case .blank: return "eye.slash"
        }
    }
}

enum Displays {
    static let modeOptions = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary

    static func online() -> [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &n)
        return Array(ids.prefix(Int(n)))
    }

    static var builtin: CGDirectDisplayID? { online().first { CGDisplayIsBuiltin($0) != 0 } }
    /// The external monitor, also when it is a macOS sharing display and so not part of the desktop.
    static var external: CGDirectDisplayID? { online().first { CGDisplayIsBuiltin($0) == 0 } ?? SharingDisplay.current }

    static func current() -> Mode? {
        if SharingDisplay.current != nil { return .blank }
        guard let b = builtin, let e = external else { return nil }
        if CGDisplayMirrorsDisplay(e) == b { return .mirrorBuiltin }
        if CGDisplayMirrorsDisplay(b) == e { return .mirrorExternal }
        return .extend
    }

    static func modes(_ d: CGDirectDisplayID) -> [CGDisplayMode] {
        (CGDisplayCopyAllDisplayModes(d, modeOptions) as? [CGDisplayMode] ?? []).filter { $0.isUsableForDesktopGUI() }
    }

    /// The mode macOS marks as the display's default (recommended) one.
    static func defaultMode(_ d: CGDirectDisplayID) -> CGDisplayMode? {
        let all = modes(d)
        return all.first { $0.ioFlags & 0x4 != 0 } ?? all.max { $0.pixelWidth * $0.pixelHeight < $1.pixelWidth * $1.pixelHeight }
    }

    /// A mode on `d` with the same point size as `target`; same pixel size preferred, then the highest refresh rate.
    static func matchingMode(_ d: CGDirectDisplayID, like target: CGDisplayMode) -> CGDisplayMode? {
        let same = modes(d).filter { $0.width == target.width && $0.height == target.height }
        let samePixels = same.filter { $0.pixelWidth == target.pixelWidth && $0.pixelHeight == target.pixelHeight }
        return (samePixels.isEmpty ? same : samePixels).max { $0.refreshRate < $1.refreshRate }
    }

    @discardableResult
    static func configure(_ body: (CGDisplayConfigRef) -> Void) -> Bool {
        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success, let cfg else { return false }
        body(cfg)
        return CGCompleteDisplayConfiguration(cfg, .permanently) == .success
    }

    static func setMode(_ d: CGDirectDisplayID, _ m: CGDisplayMode?) {
        guard let m else { return }
        if let cur = CGDisplayCopyDisplayMode(d), cur.ioDisplayModeID == m.ioDisplayModeID { return }
        configure { CGConfigureDisplayWithDisplayMode($0, d, m, nil) }
    }

    static func apply(_ mode: Mode) {
        guard mode != .singleWindow, mode != .blank else { return } // handled by WindowPresenter and BlankScreen
        guard let b = builtin, let e = external else { NSSound.beep(); return }
        // Modes 1–3 need the monitor back on the desktop. Leaving the sharing display goes into the same
        // configuration as the new layout, so macOS rearranges the screens and windows once, not twice.
        let sharing = SharingDisplay.current
        let done = configure { cfg in
            if let sharing { _ = SharingDisplay.add(cfg, sharing, sharing: false) }
            switch mode {
            case .mirrorBuiltin:
                CGConfigureDisplayMirrorOfDisplay(cfg, b, kCGNullDirectDisplay)
                CGConfigureDisplayMirrorOfDisplay(cfg, e, b)
            case .mirrorExternal:
                CGConfigureDisplayMirrorOfDisplay(cfg, e, kCGNullDirectDisplay)
                CGConfigureDisplayMirrorOfDisplay(cfg, b, e)
            default:
                CGConfigureDisplayMirrorOfDisplay(cfg, e, kCGNullDirectDisplay)
                CGConfigureDisplayMirrorOfDisplay(cfg, b, kCGNullDirectDisplay)
            }
        }
        if let sharing {
            // If macOS refused the combined change, leave the sharing display first, then set the layout.
            if !done || !SharingDisplay.wait(sharing, online: true) {
                guard SharingDisplay.set(sharing, sharing: false) else { NSSound.beep(); return }
                return apply(mode)
            }
        }
        switch mode {
        case .mirrorBuiltin:
            if let m = defaultMode(b) { setMode(b, m); setMode(e, matchingMode(e, like: m)) }
        case .mirrorExternal:
            if let m = defaultMode(e) { setMode(e, m); setMode(b, matchingMode(b, like: m)) }
        default:
            setMode(b, defaultMode(b))
            setMode(e, defaultMode(e))
        }
    }
}

// MARK: - Picker window

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var onKey: ((NSEvent) -> Bool)?
    override func keyDown(with event: NSEvent) {
        if onKey?(event) != true { super.keyDown(with: event) }
    }
    var onCancel: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

final class HoverModel: ObservableObject {
    @Published var mode: Mode?
}

struct PickerView: View {
    let current: Mode?
    let hasExternal: Bool
    @ObservedObject var hover: HoverModel
    let choose: (Mode) -> Void
    var hovered: Mode? { hover.mode }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Choose a display mode")
                .font(.system(size: 17, weight: .semibold))
            if !hasExternal {
                Text("No external monitor is connected.")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
            }
            ForEach(Mode.allCases) { mode in
                Button { choose(mode) } label: { row(mode) }
                    .buttonStyle(.plain)
                    .disabled(!hasExternal)
                    .onHover { inside in
                        if inside { hover.mode = mode } else if hover.mode == mode { hover.mode = nil }
                    }
            }
            Text("Press 1–4 or 0 to choose, Esc to close.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 420)
            }

    func row(_ mode: Mode) -> some View {
        let isCurrent = mode == current
        return HStack(spacing: 12) {
            Image(systemName: mode.symbol)
                .font(.system(size: 22))
                .frame(width: 36)
                .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)
            VStack(alignment: .leading, spacing: 2) {
                Text(mode.title).font(.system(size: 14, weight: .medium))
                Text(isCurrent && mode == .singleWindow
                     ? "Showing now. Choose again to pick another window."
                     : mode.subtitle)
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            if isCurrent {
                Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
            }
            Text("\(mode.key)")
                .font(.system(size: 12, weight: .medium))
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.5)))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(hovered == mode ? Color.accentColor.opacity(0.18) : (isCurrent ? Color.accentColor.opacity(0.08) : Color.clear))
        )
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var panel: KeyPanel?
    var previousApp: NSRunningApplication?
    var hotKeyRef: EventHotKeyRef?
    let presenter = WindowPresenter()
    let blank = BlankScreen()

    func applicationDidFinishLaunching(_ note: Notification) {
        // Only one copy runs. Opening the app again just shows the picker of the running copy.
        let me = NSRunningApplication.current
        if NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .contains(where: { $0 != me }) {
            DistributedNotificationCenter.default().postNotificationName(
                .init("io.github.boorghany.macdisplaymenu.show"), object: nil, userInfo: nil, deliverImmediately: true)
            NSApp.terminate(nil)
            return
        }
        guard setUpLoginItem() else { return }
        // Version 1.4.2 forced mode 0 on monitors that do not support a sharing display. That left them frozen
        // and off the desktop, so put such a monitor back.
        if let s = SharingDisplay.current, !SharingDisplay.supports(s) {
            SharingDisplay.set(s, sharing: false)
        }
        registerHotKey()
        // Pick a mode from scripts (object = "0"..."4"), mainly for testing.
        DistributedNotificationCenter.default().addObserver(forName: .init("io.github.boorghany.macdisplaymenu.mode"), object: nil, queue: .main) { [weak self] note in
            if let s = note.object as? String, let i = Int(s), let m = Mode(key: i) { self?.pick(m) }
        }
        // Also open the picker from scripts:
        //   swift -e 'import Foundation; DistributedNotificationCenter.default().post(name: .init("io.github.boorghany.macdisplaymenu.show"), object: nil)'
        DistributedNotificationCenter.default().addObserver(forName: .init("io.github.boorghany.macdisplaymenu.show"), object: nil, queue: .main) { [weak self] _ in
            self?.toggle()
        }
    }

    /// Starts the app at login through macOS's own login items. It must run from Applications,
    /// not from the disk image, so the login item points at a lasting copy.
    func setUpLoginItem() -> Bool {
        let path = Bundle.main.bundlePath
        if path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/") {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Move Mac Display Menu to Applications"
            alert.informativeText = "Drag Mac Display Menu from the disk image to the Applications folder, then open it from there."
            alert.runModal()
            NSApp.terminate(nil)
            return false
        }
        if SMAppService.mainApp.status != .enabled {
            do { try SMAppService.mainApp.register() }
            catch { NSLog("MacDisplayMenu: could not add the login item: %@", String(describing: error)) }
        }
        // On the first launch, show the picker once so it is clear the app is running.
        if !UserDefaults.standard.bool(forKey: "launchedBefore") {
            UserDefaults.standard.set(true, forKey: "launchedBefore")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.show() }
        }
        return true
    }

    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            let me = Unmanaged<AppDelegate>.fromOpaque(userData!).takeUnretainedValue()
            DispatchQueue.main.async { me.toggle() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        let id = EventHotKeyID(signature: OSType(0x444D_4E55), id: 1) // 'DMNU'
        // ⌘P
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_P), UInt32(cmdKey), id, GetApplicationEventTarget(), 0, &hotKeyRef)
        NSLog("DisplayMenu: ⌘P hotkey registration status %d", status)
    }

    func toggle() {
        if panel != nil { close(restoreFocus: true) } else { show() }
    }

    func show() {
        previousApp = NSWorkspace.shared.frontmostApplication
        let current: Mode? = presenter.isActive ? .singleWindow : blank.isActive ? .blank : Displays.current()
        let view = PickerView(current: current, hasExternal: Displays.external != nil, hover: HoverModel()) { [weak self] mode in
            self?.pick(mode)
        }
        let host = NSHostingView(rootView: view)
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize

        let p = KeyPanel(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .popUpMenu // above the black window that modes 4 and 0 put over the monitor
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.delegate = self

        let blur = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = 14
        blur.layer?.masksToBounds = true
        host.frame = blur.bounds
        host.autoresizingMask = [.width, .height]
        blur.addSubview(host)
        p.contentView = blur

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.midY - size.height / 2))
        }

        p.onKey = { [weak self] event in
            guard let self else { return false }
            if event.keyCode == UInt16(kVK_Escape) {
                self.close(restoreFocus: true); return true
            }
            let chars = event.charactersIgnoringModifiers ?? ""
            let digits: [String: Int] = ["0": 0, "1": 1, "2": 2, "3": 3, "4": 4, "۰": 0, "۱": 1, "۲": 2, "۳": 3, "۴": 4]
            if let k = digits[chars], let m = Mode(key: k), Displays.external != nil {
                self.pick(m); return true
            }
            return false
        }

        p.onCancel = { [weak self] in self?.close(restoreFocus: true) }

        panel = p
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
    }

    func pick(_ mode: Mode) {
        close(restoreFocus: mode != .singleWindow)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
            if mode != .blank { blank.hide() }
            guard mode == .singleWindow || mode == .blank else {
                presenter.stop()
                if Displays.current() != mode { Displays.apply(mode) }
                return
            }
            guard Displays.external != nil else { NSSound.beep(); return }
            if mode == .blank {
                presenter.stop()
                // macOS already shows its own "nothing has been shared" page on a sharing display.
                if SharingDisplay.current != nil { return }
            }
            let start = { mode == .blank ? self.blankMonitor() : self.presenter.choose() }
            if Displays.current() == .extend {
                start()
            } else {
                // Both need the monitor as a separate screen, so switch to extend first
                // and give macOS a moment to settle the new layout.
                Displays.apply(.extend)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { start() }
            }
        }
    }

    /// Mode 0. On a monitor that supports it, the monitor becomes a macOS sharing display: macOS moves its
    /// windows to the MacBook and shows its own page that says nothing has been shared. Otherwise the app
    /// covers the monitor with its own black window, and the windows stay behind it until another mode is chosen.
    func blankMonitor() {
        // Only on a monitor that macOS says supports it. Forcing it on one that does not freezes the monitor
        // on its last image and takes it off the desktop.
        if let e = Displays.external, SharingDisplay.supports(e), SharingDisplay.set(e, sharing: true) {
            blank.hide()
            return
        }
        blank.show()
    }

    func close(restoreFocus: Bool) {
        guard let p = panel else { return }
        panel = nil
        p.delegate = nil
        p.orderOut(nil)
        if restoreFocus { previousApp?.activate() }
    }

    func windowDidResignKey(_ notification: Notification) {
        close(restoreFocus: false)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
