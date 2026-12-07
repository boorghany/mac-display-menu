// SharingDisplay — the macOS sharing display. An external screen in this state leaves the desktop:
// windows move off it, and macOS shows its own page that says nothing has been shared until a window
// is shared to it. WindowServer calls this "independent output". While a screen is in this state,
// CoreGraphics no longer lists it as online, so without this file the app would think no monitor is connected.
//
// macOS turns some monitors and TVs into a sharing display by itself when they are plugged in. The app
// finds such a monitor and, for modes 1–4, puts it back on the desktop. Mode 0 makes the monitor a sharing
// display on purpose, so macOS moves the monitor's windows to the MacBook, but only when macOS says the
// monitor supports it. On a monitor that does not (an LG FHD on macOS 27, for example), forcing it froze the
// monitor on its last image and took it off the desktop, so the app uses its own black page there instead.
//
// macOS has no public API for this state. The two SkyLight functions below are looked up at run time
// and need no permission. If a macOS version lacks them, the app falls back to public CoreGraphics only.

import CoreGraphics
import Foundation

enum SharingDisplay {
    private typealias ListFn = @convention(c) (UInt32, UnsafeMutablePointer<CGDirectDisplayID>, UnsafeMutablePointer<UInt32>) -> CGError
    private typealias ConfigureFn = @convention(c) (CGDisplayConfigRef, CGDirectDisplayID, Bool) -> CGError
    private typealias SupportsFn = @convention(c) (CGDirectDisplayID) -> Bool

    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        guard let skyLight, let p = dlsym(skyLight, name) else { return nil }
        return unsafeBitCast(p, to: type)
    }
    /// Every connected display, including the ones that are not part of the desktop.
    private static let allDisplays = function("SLSGetDisplayList", as: ListFn.self)
    /// Adds "make this display a sharing display (or not)" to a CoreGraphics display configuration.
    private static let configureFn = function("SLSConfigureDisplayIndependentOutput", as: ConfigureFn.self)
    /// Whether macOS can show its own sharing page on this display.
    private static let supportsFn = function("SLSDisplaySupportsIndependentOutput", as: SupportsFn.self)

    /// True when macOS says `d` can be a sharing display. Without the function the answer is no.
    static func supports(_ d: CGDirectDisplayID) -> Bool {
        supportsFn?(d) ?? false
    }

    /// Adds "make `d` a sharing display (or not)" to a display configuration that the caller completes.
    static func add(_ cfg: CGDisplayConfigRef, _ d: CGDirectDisplayID, sharing: Bool) -> Bool {
        configureFn?(cfg, d, sharing) == .success
    }

    /// Waits up to 3 seconds until `d` is on the desktop (`online`) or off it.
    @discardableResult
    static func wait(_ d: CGDirectDisplayID, online: Bool) -> Bool {
        var waited = 0
        while (CGDisplayIsOnline(d) != 0) != online && waited < 30 {
            usleep(100_000)
            waited += 1
        }
        return (CGDisplayIsOnline(d) != 0) == online
    }

    /// The external display that is a sharing display right now, if any.
    static var current: CGDirectDisplayID? {
        guard let allDisplays else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        guard allDisplays(16, &ids, &n) == .success else { return nil }
        return ids.prefix(Int(n)).first { d in
            // Connected but offline, not built in, and a real screen (this skips the Touch Bar, which is 60 points wide).
            CGDisplayIsBuiltin(d) == 0 && CGDisplayIsOnline(d) == 0 && CGDisplayPixelsWide(d) >= 640
        }
    }

    /// Makes `d` a sharing display, or puts it back on the desktop, and waits up to 3 seconds for macOS to apply it.
    @discardableResult
    static func set(_ d: CGDirectDisplayID, sharing: Bool) -> Bool {
        guard let configureFn else { return false }
        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success, let cfg else { return false }
        guard configureFn(cfg, d, sharing) == .success else {
            CGCancelDisplayConfiguration(cfg)
            return false
        }
        guard CGCompleteDisplayConfiguration(cfg, .permanently) == .success else { return false }
        return wait(d, online: !sharing)
    }
}
