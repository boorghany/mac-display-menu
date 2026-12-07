# Mac Display Menu

**If you want the Windows <kbd>Win</kbd>+<kbd>P</kbd> experience on your Mac, and even something better (showing a single window on the monitor), this project is for you.**

<p align="center">
  <img src="docs/picker.png" width="480" alt="The Mac Display Menu picker, opened with ⌘P">
</p>

## Why this app

macOS's own way of switching between these modes is incomplete, and it has bugs. On some monitors and TVs, macOS sometimes does not show the option to choose between extend and mirror at all. Also, people who are used to <kbd>Win</kbd>+<kbd>P</kbd> on Windows find a single ⌘P shortcut much handier than going through System Settings or Control Center.

## How it works

Press **⌘P** anywhere. A small window opens in the middle of the screen, and you choose how your external monitor is used:

1. **Extend**: two separate screens.
2. **Mirror for the MacBook**: both screens show the same image at the MacBook's resolution.
3. **Mirror for the monitor**: both screens show the same image at the monitor's native resolution.
4. **Extend one window**: the monitor shows only the window you pick, live. This works well for presenting one app while you keep the rest of your screen private.

**0. Blank monitor**: the monitor shows nothing from the Mac. This is handy when you want to pause what the audience sees. How it works depends on the monitor:

- **A monitor that macOS says can be a *sharing display*** (see below): the app makes it one. macOS moves the monitor's windows to the MacBook and shows its own page saying that nothing has been shared.
- **Any other monitor**: the app covers it with a black page of its own that says "Hooray! MacBook is connected. Nothing has been shared." The monitor's windows stay where they are, hidden behind the page, so they are all in place when you choose another mode. (Version 1.4.2 forced the sharing display on these monitors too. That froze the monitor on its last image and the mouse could not reach it. Version 1.4.3 puts such a monitor back when it starts.)

<p align="center">
  <img src="docs/blank-monitor.png" width="560" alt="The app's own black page for mode 0: Hooray! MacBook is connected. Nothing has been shared.">
</p>

Click an option or press 0–4. Esc closes the window. A check mark shows the current mode.

### Monitors that macOS makes a sharing display

On recent macOS versions (seen on macOS 27), macOS sometimes turns a newly connected monitor or TV into a *sharing display*. The monitor leaves the desktop and shows macOS's own page saying that nothing has been shared. In this state macOS no longer lists the monitor as an online display, so earlier versions of the app said no monitor was connected. The app now finds such a monitor and shows mode 0 as the current mode. Choosing modes 1–4 puts the monitor back on the desktop first.

## Install

1. Download `MacDisplayMenu-<version>.dmg` from [Releases](../../releases) and open it.
2. Drag **Mac Display Menu** to **Applications**.
3. Open it from Applications. It adds itself to your login items, so it starts at every login. The app has no Dock icon. Press ⌘P to use it.

The app is not notarized by Apple. The first time you open it, macOS may say it can't verify the developer. In that case, open **System Settings › Privacy & Security** and click **Open Anyway** next to the message about Mac Display Menu.

Requirements: macOS 14 Sonoma or later, on an Apple silicon or Intel Mac.

## Permissions

Mac Display Menu uses only macOS's own APIs. It does not ask for Accessibility, Input Monitoring or Screen Recording.

- Display modes use the CoreGraphics display configuration API, which changes the same setting as System Settings › Displays.
- The ⌘P shortcut is a Carbon global hotkey.
- macOS has no public API for the sharing display, so the app looks up three private SkyLight functions at run time (`SLSGetDisplayList`, `SLSDisplaySupportsIndependentOutput` and `SLSConfigureDisplayIndependentOutput`). They need no permission. If a macOS version lacks them, the app uses only CoreGraphics, as before.
- Mode 4 uses the macOS window picker (`SCContentSharingPicker` in ScreenCaptureKit). You pick the window in the system's own interface, so macOS gives the app access to that window only. Each pick starts a new capture stream. While a window is shown, macOS displays its usual screen-sharing indicator in the menu bar.

## Mode 4 in detail

Mode 4 does not move any window or change the screen arrangement. If the screens are mirrored, it switches to extend first, because the monitor has to be a separate screen.

- **A window on the MacBook** fills the monitor. Each frame is captured at the exact pixel size it fills on the monitor, and the window's Retina pixels are scaled down, so text stays sharp.
- **A window on the monitor itself** stays where it is, at its real size, and the rest of the monitor goes black. The menu bar and the Dock stay usable. The window's app comes to the front, so clicks reach the real window under the image. The image follows the window when you move or resize it.

To pick another window, choose mode 4 again. To stop, choose modes 0–3 or use the menu-bar sharing indicator.

## Command-line tool

The `displaymode` tool ships inside the app. To use it from Terminal, link it once:

```sh
sudo ln -s "/Applications/Mac Display Menu.app/Contents/MacOS/displaymode" /usr/local/bin/displaymode
```

```sh
displaymode extend | mirror-builtin | mirror-external | blank | status | menu
```

`menu` opens the picker of the running app, and `blank` asks the running app for mode 0. Like the app, the tool finds a monitor that macOS has made a sharing display, and `extend` and the two mirror commands put it back on the desktop.

## Notes

- ⌘P is taken system-wide, so ⌘P for Print no longer reaches other apps. To use a different key, change the `RegisterEventHotKey` call in `App/main.swift` and rebuild.
- The app assumes one built-in screen and one external monitor.

## Uninstall

Quit the app with `pkill -x MacDisplayMenu` and drag it from Applications to the Trash. Its login item disappears with the app. The `uninstall.sh` script does the same, and it also removes the files of a 1.2.0 installer-package install.

## Build from source

You need the Xcode Command Line Tools (`xcode-select --install`).

```sh
./build.sh      # universal app and CLI in ./build
./package.sh    # build/MacDisplayMenu-<version>.dmg
```

## Layout

- `App/main.swift`: display modes, the picker window and the hotkey.
- `App/WindowPresenter.swift`: mode 4, which shows one window on the monitor.
- `App/BlankScreen.swift`: mode 0, the blank monitor.
- `Shared/SharingDisplay.swift`: finds a monitor that macOS has made a sharing display, and puts it back on the desktop. Used by the app and the CLI.
- `cli/main.swift`: the command-line tool.

## License

MIT
