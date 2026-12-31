import CoreGraphics
import Darwin
import Foundation

/// macOS "secure input": while an app has it on (usually because a password field has the focus), key
/// presses reach the front app only. Global shortcuts, dictation apps and our own remaps go quiet,
/// and nothing says why. Normal for the time of a password; some programs keep it on far longer.
///
/// macOS also gives a process id for it, but that one follows the app in front, even when a program
/// in the background turned secure input on. So it's never used to name anyone.
public enum SecureInput {
    public static func isOn() -> Bool {
        isOn(in: CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:])
    }

    static func isOn(in session: [String: Any]) -> Bool {
        ((session["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value ?? 0) > 0
    }
}

/// Decides when secure input is worth telling: only once it has lasted `patience`, so typing a
/// password doesn't raise anything. Pure state with explicit times; the app feeds it `SecureInput.isOn`.
public struct SecureInputWatch {
    public static let defaultPatience: TimeInterval = 3

    public enum Change: Equatable {
        /// Keys have been hidden for a while.
        case blocked
        /// Free again, after this long.
        case freed(after: TimeInterval)
    }

    public let patience: TimeInterval
    private var since: TimeInterval?
    public private(set) var isBlocked = false

    public init(patience: TimeInterval = defaultPatience) { self.patience = patience }

    /// What changed for the user with this reading, if anything.
    public mutating func update(isOn: Bool, at time: TimeInterval) -> Change? {
        guard isOn else {
            defer { since = nil; isBlocked = false }
            guard let since, isBlocked else { return nil }
            return .freed(after: time - since)
        }
        let start = since ?? time
        since = start
        guard !isBlocked, time - start >= patience else { return nil }
        isBlocked = true
        return .blocked
    }
}

/// Windowless Chromes run by automated tests (Playwright, Puppeteer). One that fills in a password
/// turns secure input on for the whole Mac, with nothing to see on screen: the first suspect to name.
public enum TestBrowsers {
    /// The folders the running ones were started in, home shortened to `~`. Empty when there are none.
    public static func folders() -> [String] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64) // some may start in between
        let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        guard filled > 0 else { return [] }
        let found = pids.prefix(Int(filled)).filter { path(of: $0).map(isTestBrowser) ?? false }.compactMap(folder)
        return tidy(found, home: NSHomeDirectory())
    }

    static func isTestBrowser(_ path: String) -> Bool {
        // "headless_shell": its name before 2024. A suffix: a renamed copy started by a wrapper.
        let name = (path as NSString).lastPathComponent
        return name.hasPrefix("chrome-headless-shell") || name.hasPrefix("headless_shell")
    }

    static func tidy(_ folders: [String], home: String) -> [String] {
        Set(folders).subtracting(["", "/"]).sorted().map { folder in
            folder == home || folder.hasPrefix(home + "/") ? "~" + folder.dropFirst(home.count) : folder
        }
    }

    private static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }

    private static func folder(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafeBytes(of: &info.pvi_cdir.vip_path) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
