import CoreGraphics
import Foundation

/// macOS "secure input": while an app has it on (usually because a password field has the focus), key
/// presses reach the front app only. Global shortcuts, dictation apps and our own remaps go quiet,
/// and nothing says why. Normal for the time of a password; some apps keep it on far longer.
public enum SecureInput {
    /// The process that holds secure input right now, nil when nobody does.
    public static func holder() -> pid_t? {
        holder(in: CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:])
    }

    static func holder(in session: [String: Any]) -> pid_t? {
        guard let pid = (session["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value, pid > 0 else { return nil }
        return pid
    }
}

/// Decides when a hold is worth telling: only once it has lasted `patience`, so typing a password
/// doesn't raise anything. Pure state with explicit times; the app feeds it what `SecureInput` reads.
public struct SecureInputWatch {
    public static let defaultPatience: TimeInterval = 3

    public enum Change: Equatable {
        /// Keys have been hidden for a while, by this process (again when another one takes over).
        case blocked(by: pid_t)
        /// Free again, after this long.
        case freed(after: TimeInterval)
    }

    public let patience: TimeInterval
    private var since: TimeInterval?
    /// The process to name in the alert, nil when there is nothing to tell.
    public private(set) var blocker: pid_t?

    public init(patience: TimeInterval = defaultPatience) { self.patience = patience }

    /// What changed for the user with this reading, if anything.
    public mutating func update(holder: pid_t?, at time: TimeInterval) -> Change? {
        guard let holder else {
            defer { since = nil; blocker = nil }
            guard let since, blocker != nil else { return nil }
            return .freed(after: time - since)
        }
        // Keys stay hidden when the hold passes from one app to another: the clock keeps running.
        let start = since ?? time
        since = start
        guard time - start >= patience, holder != blocker else { return nil }
        blocker = holder
        return .blocked(by: holder)
    }
}
