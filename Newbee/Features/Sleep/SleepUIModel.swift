import Foundation
import NewbeeKit
import Observation

/// View model for the sleep timer: starts and ends it from Home, presents the sleep sheet (new or
/// edit), and offers undo. The timer itself lives in `SleepLog`, which the Live Activity's
/// "Woke up" button and iCloud changes also go through.
///
/// It's in the SwiftUI environment, so any screen can call `presentNew()` or `presentEdit(id:)`;
/// `RootView` hosts the sheet and each tab hosts the undo toast.
@MainActor
@Observable
final class SleepUIModel {
    /// What the sheet is editing. A new value presents the sheet.
    struct EditorRequest: Identifiable, Equatable {
        let id = UUID()
        var draft: SleepDraft
    }

    /// "Nap saved · 45 min  [Undo]".
    struct Toast: Identifiable, Equatable {
        enum UndoAction: Equatable {
            case save(SleepLog.SaveResult)
            case delete(SleepEntry)
        }

        let id = UUID()
        var message: String
        var undo: UndoAction
    }

    @ObservationIgnored let log: SleepLog
    /// Called after every change, to move the wake-up reminder and the Live Activity.
    @ObservationIgnored private let onChange: @MainActor () -> Void
    @ObservationIgnored private let onRefresh: @MainActor () async -> Void

    var editor: EditorRequest?
    var toast: Toast?
    var errorMessage: String?
    /// Changes on every event that should produce a haptic.
    private(set) var feedback: FeedbackEvent?

    init(
        log: SleepLog,
        onChange: @escaping @MainActor () -> Void = {},
        onRefresh: @escaping @MainActor () async -> Void = {}
    ) {
        self.log = log
        self.onChange = onChange
        self.onRefresh = onRefresh
    }

    var running: SleepEntry? { log.running }

    /// How long the baby has been awake, or `nil` when that says nothing useful: no sleep logged
    /// yet, or none for over a day.
    func awakeTime(at now: Date) -> TimeInterval? {
        guard let end = log.latest?.endedAt else { return nil }
        let awake = max(0, now.timeIntervalSince(end))
        return awake < 24 * 3600 ? awake : nil
    }

    // MARK: - Timer

    func start() {
        guard !isDoubleTap(after: log.latest?.endedAt) else { return }
        perform {
            guard let result = try log.start() else { return }
            toast = Toast(message: String(localized: "Sleep timer started"), undo: .save(result))
        }
    }

    func wake() {
        guard !isDoubleTap(after: running?.startedAt) else { return }
        perform(.success) {
            guard let result = try log.wake() else { return }
            toast = Toast(message: SleepText.saved(result.saved), undo: .save(result))
        }
    }

    /// Start and Woke up share a spot on Home, so the second tap of a double tap lands on the
    /// other one.
    private func isDoubleTap(after change: Date?) -> Bool {
        guard let change else { return false }
        return (0..<1).contains(log.clock.now.timeIntervalSince(change))
    }

    /// Settings' "Refresh Live Activity" puts the sleep one back too.
    func refreshLiveActivity() async {
        await onRefresh()
    }

    // MARK: - Editing

    /// Opens the sheet on a past sleep ending at `time` (default: now).
    func presentNew(endingAt time: Date? = nil) {
        editor = EditorRequest(draft: log.newDraft(endingAt: time))
    }

    func presentEdit(id: UUID) {
        do {
            if let draft = try log.editDraft(id: id) {
                editor = EditorRequest(draft: draft)
            } else {
                errorMessage = String(localized: "That sleep no longer exists.")
                log.reload()
            }
        } catch {
            fail(error)
        }
    }

    /// Saves the draft. Returns whether it was saved, so the sheet knows to close.
    @discardableResult
    func save(_ draft: SleepDraft) -> Bool {
        perform(.success) {
            let result = try log.save(draft)
            editor = nil
            toast = Toast(
                message: result.previous == nil ? SleepText.saved(result.saved) : String(localized: "Sleep updated"),
                undo: .save(result)
            )
        }
    }

    func delete(id: UUID) {
        perform {
            guard let deleted = try log.delete(id: id) else { return }
            if editor?.draft.id == id { editor = nil }
            toast = Toast(message: String(localized: "Sleep deleted"), undo: .delete(deleted))
        }
    }

    func undo() {
        guard let toast else { return }
        self.toast = nil
        perform {
            switch toast.undo {
            case .save(let result): try log.undo(result)
            case .delete(let entry): try log.restore(entry)
            }
        }
    }

    func dismissToast(id: Toast.ID) {
        if toast?.id == id { toast = nil }
    }

    // MARK: - Internals

    @discardableResult
    private func perform(_ kind: FeedbackEvent.Kind = .light, _ work: () throws -> Void) -> Bool {
        do {
            try work()
            feedback = FeedbackEvent(kind: kind)
            onChange()
            return true
        } catch let problem as SleepValidationError {
            feedback = FeedbackEvent(kind: .warning)
            errorMessage = SleepText.message(for: problem)
        } catch {
            fail(error)
        }
        return false
    }

    private func fail(_ error: Error) {
        feedback = FeedbackEvent(kind: .warning)
        errorMessage = String(localized: "That didn't work. (\(error.localizedDescription))")
    }
}
