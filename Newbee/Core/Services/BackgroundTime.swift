import UIKit

/// A little time from iOS to finish work after the app leaves the foreground, or while it runs in
/// the background only for a Lock Screen button or a push.
///
/// iOS can suspend the app as soon as nothing asks it to wait, even mid-`await`, so the time must
/// be asked for before the caller returns to iOS: make one of these first, then start the work.
/// If the time runs out before `end()`, it is handed back on its own rather than letting iOS stop
/// the app for overrunning it.
@MainActor
final class BackgroundTime {
    private var task: UIBackgroundTaskIdentifier = .invalid

    init(_ name: String) {
        // UIKit keeps the handler, and with it this object, only until the time is handed back.
        task = UIApplication.shared.beginBackgroundTask(withName: name) {
            self.end()
        }
    }

    /// Hands the time back. Safe to call more than once.
    func end() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}
