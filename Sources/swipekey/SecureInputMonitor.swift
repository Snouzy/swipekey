import AppKit
import SwipeKeyCore

/// Watches secure input once a second, for the menu bar and the log.
final class SecureInputMonitor {
    static let title = "shortcuts are blocked"

    var isBlocked: Bool { watch.isBlocked }
    /// Called on the main queue when `isBlocked` changes.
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

    /// What the menu says about it: macOS doesn't tell who does this, so these are leads, not names.
    static func advice(testFolders: [String]) -> [String] {
        let password = "The cursor is in a password field: click a normal text field"
        guard !testFolders.isEmpty else { return [password] }
        let shown = testFolders.prefix(3).map { "Maybe browser tests running in \($0)" }
        let more = testFolders.count > 3 ? ["and in \(testFolders.count - 3) more"] : []
        return shown + more + ["Or a password field: click a normal text field"]
    }

    private func check() {
        guard let change = watch.update(isOn: SecureInput.isOn(), at: ProcessInfo.processInfo.systemUptime) else { return }
        switch change {
        case .blocked:
            let tests = TestBrowsers.folders()
            let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "none"
            onLog?("secure input: shortcuts blocked (browser tests: \(tests.isEmpty ? "none" : tests.joined(separator: ", ")); in front: \(front))")
        case let .freed(seconds):
            onLog?("secure input: free again after \(Int(seconds.rounded())) s")
        }
        onChange?()
    }
}
