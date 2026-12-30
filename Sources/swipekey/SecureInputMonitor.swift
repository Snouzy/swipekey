import AppKit
import SwipeKeyCore

/// Watches secure input once a second and names the app that keeps it on, for the menu bar and the log.
final class SecureInputMonitor {
    /// What the menu bar says about the app that hides the keys.
    struct Blocker {
        let name: String
        /// Nil when the process isn't an app one can switch to, or is gone.
        let app: NSRunningApplication?
        /// It quit without letting go: macOS only frees the keys when the session locks.
        let isGone: Bool

        var title: String { isGone ? "An app that quit is blocking shortcuts" : "\(name) is blocking shortcuts" }
        var advice: String {
            isGone ? "Lock your screen (⌃⌘Q) and unlock it" : "Click a normal text field there, not a password"
        }

        init(pid: pid_t) {
            app = NSRunningApplication(processIdentifier: pid)
            // EPERM means alive but someone else's (loginwindow, for one).
            isGone = app == nil && kill(pid, 0) != 0 && errno == ESRCH
            var buffer = [CChar](repeating: 0, count: 256)
            let known = proc_name(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
            name = app?.localizedName ?? known ?? "Process \(pid)"
        }
    }

    private(set) var blocker: Blocker?
    /// Called on the main queue when `blocker` appears, changes or goes away.
    var onChange: (() -> Void)?
    var onLog: ((String) -> Void)?

    private var watch = SecureInputWatch()
    private var timer: Timer?

    func start() {
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.check() }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func check() {
        guard let change = watch.update(holder: SecureInput.holder(), at: ProcessInfo.processInfo.systemUptime) else { return }
        switch change {
        case let .blocked(pid):
            let blocker = Blocker(pid: pid)
            self.blocker = blocker
            onLog?("secure input: \(blocker.title) (pid \(pid))")
        case let .freed(seconds):
            blocker = nil
            onLog?("secure input: free again after \(Int(seconds.rounded())) s")
        }
        onChange?()
    }
}
