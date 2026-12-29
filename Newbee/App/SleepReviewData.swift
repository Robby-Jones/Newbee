import Foundation
import NewbeeKit
import SwiftData

/// Sample sleep for review screenshots (`ReviewScreenshots.testSleepTimer`). UI tests only:
/// `-uiTesting -sleepReview awake` (a finished nap) or `asleep` (also a sleep in progress, with
/// the wake-up reminder on).
@MainActor
enum SleepReviewData {
    static func seedIfRequested(into container: ModelContainer, preferences: AppPreferences, clock: any AppClock) {
        guard AppConfiguration.isUITesting, let mode = UserDefaults.standard.string(forKey: "sleepReview") else { return }
        let repository = SwiftDataSleepRepository(container: container)
        let now = clock.now
        func save(from start: Double, to end: Double?, notes: String = "") {
            let entry = SleepEntry(
                startedAt: now.addingTimeInterval(-start * 60), endedAt: end.map { now.addingTimeInterval(-$0 * 60) }, notes: notes
            )
            try? repository.save(entry, modifiedAt: now)
        }
        save(from: 240, to: 175)
        save(from: 125, to: 80, notes: "Bassinet")
        if mode == "asleep" {
            save(from: 42.3, to: nil)
            preferences.wakeUpReminder = WakeUpReminderSettings(isEnabled: true)
        }
    }
}
