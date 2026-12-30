import AppKit
import Foundation
import SwipeKeyCore

let usage = """
usage: swipekey [--config <path>] [--debug] [--print-default-config] [--record <dir>]

  --config <path>          Config file (default: ~/.config/swipekey/config.json)
  --debug                  Log every recognized gesture
  --print-default-config   Print the built-in config as JSON and exit
  --record <dir>           Record a few guided gestures as traces for the tests, and exit
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("swipekey: \(message)\n".utf8))
    exit(1)
}

// Under launchd stdout is a file: flush each line so the log is readable live.
setvbuf(stdout, nil, _IOLBF, 0)

let timestampFormatter = ISO8601DateFormatter()
func log(_ message: String) {
    print("[\(timestampFormatter.string(from: Date()))] \(message)")
}

var configURL = Config.defaultURL
var debug = false
var args = CommandLine.arguments.dropFirst()
while let arg = args.popFirst() {
    switch arg {
    case "--config":
        guard let path = args.popFirst() else { fail("--config needs a path") }
        configURL = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
    case "--debug":
        debug = true
    case "--print-default-config":
        print(try Config.default.jsonString())
        exit(0)
    case "--record":
        guard let path = args.popFirst() else { fail("--record needs a directory") }
        Recorder.run(into: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
    case "-h", "--help":
        print(usage)
        exit(0)
    default:
        fail("unknown argument \(arg)\n\(usage)")
    }
}

let config: Config
if FileManager.default.fileExists(atPath: configURL.path) {
    do { config = try Config.load(from: configURL) } catch { fail("invalid config \(configURL.path): \(error)") }
} else {
    config = .default
    log("No config at \(configURL.path), using defaults (3-finger swipe up → Return).")
}

// Posting key events is gated by its own check (CGPreflightPostEventAccess), which can differ
// from the general Accessibility trust; CGRequestPostEventAccess shows the system prompt once.
let canPostEvents = CGPreflightPostEventAccess() || CGRequestPostEventAccess()
log("Permissions: post key events \(canPostEvents ? "yes" : "no"), accessibility trusted \(AXIsProcessTrusted() ? "yes" : "no").")
if !canPostEvents {
    log("Swipekey can't send keystrokes: allow it in System Settings → Privacy & Security → Accessibility, then restart it.")
}

let foreground: Foreground
do { foreground = Foreground(try ExclusionList(config.exclusions)) } catch { fail("invalid exclusion: \(error)") }
foreground.onLog = log

let engine: Engine
do { engine = try Engine(config: config) } catch { fail("\(error)") }
engine.isExcluded = foreground.isExcluded
engine.onActionError = { gesture, error in log("action for \(gesture) failed: \(error)") }
engine.onNearMiss = { miss in log("near miss: \(miss)") }
engine.onHeldIgnored = { seen in log("saw \(seen): no binding for it, running the plain one") }

guard let deviceCount = MultitouchSource.start(engine) else {
    fail("could not load MultitouchSupport.framework")
}
if deviceCount == 0 { fail("no multitouch device found") }
log("swipekey running on \(deviceCount) device(s) with \(config.bindings.count) binding(s).")

// Rewrite key events listed in "remaps" (only installed once there are some: zero cost otherwise).
var keyRemapTap: KeyRemapTap?

/// Puts remaps into effect: installs the tap for the first one, then swaps the rules live.
func applyRemaps(_ remaps: [KeyRemap]) throws {
    let remapper = try KeyRemapper(remaps), doubleTaps = try DoubleTapper(remaps)
    foreground.remapsWatchURLs = remaps.contains { $0.from.url != nil }
    if let keyRemapTap {
        keyRemapTap.update(remapper, doubleTaps: doubleTaps)
    } else if !remaps.isEmpty {
        let tap = KeyRemapTap(remapper, doubleTaps: doubleTaps)
        tap.isExcluded = foreground.isExcluded
        tap.isWithin = foreground.isWithin
        if debug { tap.onRemap = { from, to, sender in log("remap key \(from) -> \(to) from \(sender)") } }
        guard tap.start() else { throw ConfigError("Could not install the key remapper (Accessibility permission?).") }
        keyRemapTap = tap
    }
    if !remaps.isEmpty { log("Remapping \(remaps.count) key(s).") }
}
do {
    _ = try KeyRemapper(config.remaps)
    _ = try DoubleTapper(config.remaps)
} catch { fail("invalid remap: \(error)") }
// Valid but not installed (no Accessibility permission yet): said in the log, the rest runs.
do { try applyRemaps(config.remaps) } catch { log("\(error)") }

// Keep multi-finger swipes from also scrolling the window under the cursor.
var scrollBlocker: ScrollBlocker?
if config.blockScrollWithFingers > 0 {
    let blocker = ScrollBlocker(minFingers: config.blockScrollWithFingers) { engine.activeFingers }
    if debug { blocker.onScroll = { n, phase, momentum, dropped in log("scroll fingers=\(n) phase=\(phase) momentum=\(momentum) \(dropped ? "DROPPED" : "passed")") } }
    if blocker.start() {
        scrollBlocker = blocker
        log("Blocking scroll while \(config.blockScrollWithFingers)+ fingers touch the trackpad.")
    } else {
        log("Could not install the scroll filter (Accessibility permission?): swipes may also scroll.")
    }
}

// After sleep, MultitouchSupport devices stop sending frames: restart them on wake.
let workspaceCenter = NSWorkspace.shared.notificationCenter
workspaceCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
    _ = MultitouchSource.start(engine)
}

/// Restarts swipekey in place with the config file as it is now, so every setting applies.
/// The config is checked first: a broken file keeps the running instance and says why.
func reloadConfig() throws {
    if FileManager.default.fileExists(atPath: configURL.path) {
        let next = try Config.load(from: configURL)
        _ = try Engine(config: next)
        _ = try KeyRemapper(next.remaps)
        _ = try DoubleTapper(next.remaps)
        _ = try ExclusionList(next.exclusions)
    }
    log("Reloading \(configURL.path).")
    MultitouchSource.stop()
    // Same pid and same signed binary: launchd keeps tracking it and Accessibility stays granted.
    execv(Bundle.main.executablePath ?? CommandLine.arguments[0], CommandLine.unsafeArgv)
    throw ConfigError("Could not restart: \(String(cString: strerror(errno)))")
}

// A background app (LSUIElement): no Dock icon unless asked, only the optional menu bar icon.
let app = NSApplication.shared
func showDockIcon(_ shown: Bool) {
    app.setActivationPolicy(shown ? .regular : .accessory)
}
showDockIcon(config.dockIcon)
let store = ConfigStore(config: config, url: configURL, engine: engine)
store.applyRemaps = applyRemaps
store.applyExclusions = foreground.update
foreground.start()
let settingsWindow = SettingsWindow(store: store)
store.onDockIconChange = showDockIcon

/// Opening the settings brings back a Dock icon that Quit took away.
func openSettings() {
    showDockIcon(store.config.dockIcon)
    settingsWindow.show()
}

/// A click on the Dock icon opens the settings; Quit in the Dock only takes the icon away.
/// (The menu bar's Quit exits directly and never comes here.)
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let reason = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: kAEQuitReason)?.enumCodeValue
        guard DockQuit.staysInMenuBar(menuBarIcon: store.config.menuBarIcon, systemReason: reason) else {
            MultitouchSource.stop()
            return .terminateNow
        }
        settingsWindow.hide()
        showDockIcon(false)
        return .terminateCancel
    }
}
let appDelegate = AppDelegate()
app.delegate = appDelegate
var menuBar: MenuBar?
let secureInput = SecureInputMonitor()
secureInput.onLog = log
secureInput.start()

func showMenuBar(_ shown: Bool) {
    if shown, menuBar == nil {
        menuBar = MenuBar(store: store, secureInput: secureInput, reload: {
            do { try reloadConfig() } catch { MenuBar.show(error) }
        }, openSettings: openSettings)
    } else if !shown {
        menuBar?.remove()
        menuBar = nil
    }
}
showMenuBar(config.menuBarIcon)
store.onMenuBarIconChange = showMenuBar
engine.onGesture = { trigger in
    if debug { log("gesture: \(trigger)") }
    menuBar?.gestureFired(trigger)
}

signal(SIGINT, SIG_IGN)
signal(SIGTERM, SIG_IGN)
let signalSources = [SIGINT, SIGTERM].map { sig in
    let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    source.setEventHandler {
        MultitouchSource.stop()
        exit(0)
    }
    source.resume()
    return source
}

app.run()
