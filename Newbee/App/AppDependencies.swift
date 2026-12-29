import Foundation
import NewbeeKit
import NewbeeShared
import SwiftData
import UIKit

/// The app's composition root. One instance is shared by the UI and by App Intents
/// (which run in the app process), so every command goes through the same services.
@MainActor
final class AppDependencies {
    static let shared = AppDependencies()

    let clock: any AppClock
    /// `nil` if the store failed to open; the UI shows a recovery screen instead of resetting data.
    let modelContainer: ModelContainer?
    let storeError: Error?

    /// Keeps the Live Activity in step with the session: `LiveActivityCoordinator` in the app,
    /// a no-op for in-memory stores (previews, UI and integration tests).
    let liveActivity: any LiveActivitySyncing
    /// The single owner of the active feeding session (docs/TIMER_ENGINE.md).
    let sessionManager: FeedingSessionManager
    /// What Lock Screen and Dynamic Island buttons reach: `sessionManager`, then an iCloud send.
    /// Kept here because `LiveActivityIntentRouter` holds it weakly.
    let liveActivityButtons: LiveActivityButtons
    /// Launch, foreground and clock-change reconciliation.
    let recovery: RecoveryCoordinator
    /// Shared by recovery and the Live Activity's "Still feeding?" hint so both agree on thresholds.
    let recoveryPolicy: RecoveryPolicy
    /// Bottle feeds: instant entries, separate from the breastfeeding session manager.
    let bottleLog: BottleLog
    /// Pumping sessions: entered by hand like bottles, never counted as feeds.
    let pumpLog: PumpLog
    /// The sleep timer: naps and night sleep, separate from feeds.
    let sleepLog: SleepLog
    /// The sleep timer's Live Activity. `nil` for in-memory stores, like `homeWidget`.
    let sleepActivity: SleepActivityCoordinator?
    /// Units, presets, reminders and appearance (App Group `UserDefaults`).
    let preferences: AppPreferences
    /// Feed-due and "Still feeding?" local notifications.
    let reminders: ReminderScheduler
    /// The baby's profile photo (Settings, Home).
    let babyPhoto: BabyPhotoStore
    /// iCloud sync status, and the signal that another device's changes arrived.
    let cloudSync: CloudSyncMonitor
    /// Settings → iCloud → "Sync with iCloud": off on a fresh install. `nil` when this run
    /// doesn't sync.
    let cloudSyncSwitch: CloudSyncSwitch?
    /// Syncs feeds and the baby profile with iCloud. `nil` when this run doesn't sync (tests,
    /// previews, a build without an iCloud container).
    let cloudEngine: CloudSyncEngine?
    /// Sharing the log with the other parent. `nil` whenever `cloudEngine` is.
    let cloudSharing: CloudSharing?
    /// Who is on duty tonight (docs/NIGHT_SHIFT.md).
    let nightShift: NightShiftModel
    /// Keeps the Home Screen widget in step with the feeds. `nil` for in-memory stores
    /// (previews, UI and integration tests), which have no widget to feed.
    let homeWidget: HomeWidgetSync?

    init(
        clock: any AppClock = SystemClock(),
        storage: PersistenceController.Storage? = nil,
        liveActivity: (any LiveActivitySyncing)? = nil,
        sleepActivityClient: (any SleepActivityClient)? = nil,
        notifications: (any NotificationClient)? = nil,
        alarms: (any NightAlarmClient)? = nil,
        defaults: UserDefaults? = nil
    ) {
        self.clock = clock
        let resolvedStorage = storage ?? (AppConfiguration.isUITesting ? .inMemory : .appGroup)
        let container: ModelContainer?
        let error: Error?
        do {
            container = try PersistenceController.makeContainer(resolvedStorage)
            error = nil
        } catch let openError {
            container = nil
            error = openError
        }
        modelContainer = container
        storeError = error
        let isAppStore: Bool
        if case .appGroup = resolvedStorage { isAppStore = true } else { isAppStore = false }
        // Only the real store syncs, and only in a build that has an iCloud container.
        let cloudKitContainerID = isAppStore && container != nil ? AppConfiguration.cloudKitContainerID : nil
        let userDefaults = defaults ?? AppPreferences.makeDefaults()
        let syncSwitch = cloudKitContainerID == nil ? nil : CloudSyncSwitch(
            defaults: userDefaults,
            isExistingInstall: Self.isExistingInstall(defaults: userDefaults)
        )
        cloudSyncSwitch = syncSwitch
        let cloudSync = CloudSyncMonitor(containerID: cloudKitContainerID, isEnabled: syncSwitch?.isOn ?? false)
        self.cloudSync = cloudSync
        let nightShiftStore = NightShiftStore(defaults: userDefaults)
        let engine: CloudSyncEngine?
        let sharing: CloudSharing?
        if let cloudKitContainerID, let container, let file = try? CloudSyncStateFile.standard() {
            let cloudEngine = CloudSyncEngine(
                containerID: cloudKitContainerID, modelContainer: container, nightShift: nightShiftStore,
                monitor: cloudSync, file: file, clock: clock
            )
            engine = cloudEngine
            sharing = CloudSharing(engine: cloudEngine, modelContainer: container)
        } else {
            engine = nil
            sharing = nil
        }
        cloudEngine = engine
        cloudSharing = sharing
        if let container, ScreenshotSampleData.isRequested {
            ScreenshotSampleData.seed(into: container, clock: clock)
        }

        let repository: any FeedingRepository
        let bottleRepository: any BottleRepository
        let pumpRepository: any PumpRepository
        let sleepRepository: any SleepRepository
        if let container {
            repository = SwiftDataFeedingRepository(container: container)
            bottleRepository = SwiftDataBottleRepository(container: container)
            pumpRepository = SwiftDataPumpRepository(container: container)
            sleepRepository = SwiftDataSleepRepository(container: container)
        } else {
            let reason = error?.localizedDescription ?? "unknown error"
            repository = UnavailableFeedingRepository(reason: reason)
            bottleRepository = UnavailableBottleRepository(reason: reason)
            pumpRepository = UnavailablePumpRepository(reason: reason)
            sleepRepository = UnavailableSleepRepository(reason: reason)
        }
        bottleLog = BottleLog(repository: bottleRepository, clock: clock)
        pumpLog = PumpLog(repository: pumpRepository, clock: clock)
        // Settings follow the parent's iCloud account whenever feeds do.
        let preferences = AppPreferences(
            defaults: userDefaults,
            cloud: cloudKitContainerID == nil ? nil : NSUbiquitousKeyValueStore.default,
            cloudIsOn: syncSwitch?.isOn ?? false
        )
        self.preferences = preferences
        if let container {
            SleepReviewData.seedIfRequested(into: container, preferences: preferences, clock: clock)
        }
        let sleepLog = SleepLog(repository: sleepRepository, clock: clock)
        self.sleepLog = sleepLog
        let babyName: @MainActor () -> String = { [container] in
            guard let context = container?.mainContext else { return "" }
            return Baby.primary(in: context)?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }

        let isInMemory: Bool
        if case .inMemory = resolvedStorage { isInMemory = true } else { isInMemory = false }
        // Only the real store takes over a photo file saved by builds before schema V3.
        babyPhoto = BabyPhotoStore(
            container: container,
            legacyDirectory: isAppStore ? BabyPhotoStore.legacyDirectory : nil,
            liveActivityAvatarURL: isAppStore ? LiveActivityAvatar.fileURL : nil
        )
        // Only the real app rings alarms.
        let nightAlarms: any NightAlarmClient = alarms ?? (isAppStore ? SystemNightAlarmClient() : NoNightAlarmClient())
        let reminders = ReminderScheduler(
            preferences: preferences,
            feedingRepository: repository,
            bottleRepository: bottleRepository,
            sleepRepository: sleepRepository,
            // Only the real store notifies: UI tests, previews and test stores never prompt.
            client: notifications ?? (isAppStore ? SystemNotificationClient() : NoNotificationClient(looksAllowed: ScreenshotSampleData.isRequested)),
            clock: clock,
            alarms: nightAlarms
        )
        reminders.babyName = babyName
        self.reminders = reminders
        let nightShift = NightShiftModel(
            store: nightShiftStore, preferences: preferences, sharing: sharing, engine: engine,
            reminders: reminders, alarms: nightAlarms, modelContainer: container, clock: clock
        )
        self.nightShift = nightShift
        // The shift decides which phone rings, so every change to it replans the reminders.
        reminders.nightShift = { [nightShift] in nightShift.reminderContext() }
        nightShiftStore.onChange = { [reminders] in
            Task { await reminders.reschedule() }
        }
        nightShiftStore.onLocalChange = { [engine] in
            engine?.localDataDidChange()
        }

        // One policy for recovery, the Live Activity's "Still feeding?" hint and the notification,
        // at the threshold chosen in Settings (read at launch).
        let policy = RecoveryPolicy(stillFeedingThreshold: preferences.reminders.stillFeedingThreshold)
        let activity: any LiveActivitySyncing
        if let liveActivity {
            activity = liveActivity
        } else if isInMemory {
            activity = NoLiveActivities()
        } else {
            // Same clock as the manager; stale hint at the same threshold as the recovery prompt.
            activity = LiveActivityCoordinator(
                client: ActivityKitClient(),
                clock: clock,
                planner: LiveActivityPlanner(staleAfter: policy.effectiveThreshold)
            )
        }
        (activity as? LiveActivityCoordinator)?.babyName = babyName
        (activity as? LiveActivityCoordinator)?.countFrom = { [preferences] in
            preferences.reminders.basis
        }
        (activity as? LiveActivityCoordinator)?.theme = { [preferences] in
            preferences.colorTheme
        }
        (activity as? LiveActivityCoordinator)?.cardColor = { [preferences] in
            preferences.liveActivityColor
        }
        (activity as? LiveActivityCoordinator)?.islandIcon = { [preferences] in
            preferences.islandIcon
        }
        (activity as? LiveActivityCoordinator)?.startingSide = { [preferences] in
            preferences.startingSide
        }
        var sleepClient = sleepActivityClient
        if sleepClient == nil, !isInMemory { sleepClient = ActivityKitSleepClient() }
        if let sleepClient {
            sleepActivity = SleepActivityCoordinator(client: sleepClient, clock: clock) { [sleepLog, reminders, preferences] in
                sleepLog.running.map {
                    SleepActivityAttributes.ContentState(
                        sleepID: $0.id,
                        startedAt: $0.startedAt,
                        remindAt: reminders.wakeUpTime(for: $0),
                        theme: preferences.colorTheme,
                        cardColor: preferences.liveActivityColor
                    )
                }
            }
        } else {
            sleepActivity = nil
        }
        // The Home Screen widget hears about every change the Live Activity does, so it wraps
        // the Live Activity's sync (only for the real store: the widget reads the App Group).
        var homeWidget: HomeWidgetSync?
        if isAppStore, let store = HomeWidgetStore.appGroup {
            let widget = HomeWidgetSync(wrapping: activity, store: store)
            widget.babyName = { [container] in
                guard let context = container?.mainContext else { return "" }
                return Baby.primary(in: context)?.name ?? ""
            }
            widget.countFrom = { [preferences] in preferences.reminders.basis }
            widget.theme = { [preferences] in preferences.colorTheme }
            widget.appearance = { [preferences] in
                switch preferences.appearance {
                case .system: .system
                case .light: .light
                case .dark: .dark
                }
            }
            homeWidget = widget
        }
        self.homeWidget = homeWidget
        // Bottles too: the Live Activity counts from the latest feed of either kind.
        let manager = FeedingSessionManager(
            repository: repository, clock: clock, liveActivity: homeWidget ?? activity, reminders: reminders, bottles: bottleRepository
        )
        manager.startingSide = preferences.startingSide
        // The widget redraws as soon as a change is saved, without waiting for the reminders
        // and the Live Activity, so it's current when the parent goes back to the Home Screen.
        if let widgetSync = homeWidget ?? (activity as? HomeWidgetSync) {
            manager.feedsWillSync = { [weak widgetSync] snapshot, lastBottle in
                widgetSync?.update(snapshot, lastBottle: lastBottle)
            }
        }
        recoveryPolicy = policy
        self.liveActivity = activity
        sessionManager = manager
        // A button may be all iOS woke the app for: the change goes to iCloud before it returns.
        liveActivityButtons = LiveActivityButtons(manager: manager) { [engine] in
            engine?.sendBeforeSuspending()
        }
        recovery = RecoveryCoordinator(manager: manager, policy: policy)
    }

    /// Whether the app ran on this device before "Sync with iCloud" existed, when sync was always
    /// on: onboarding was done, or sync had saved its state.
    static func isExistingInstall(defaults: UserDefaults) -> Bool {
        if defaults.bool(forKey: AppPreferences.Key.onboardingComplete) { return true }
        guard let file = try? CloudSyncStateFile.standard() else { return false }
        return FileManager.default.fileExists(atPath: file.url.path)
    }

    /// A bottle was logged, edited, deleted or restored (Home, History, Calendar). It may now be,
    /// or no longer be, the last feed, so the feed reminder is moved first, then the Live
    /// Activity's since-last-feed count. `logged` names a newly logged bottle, which may bring
    /// the Live Activity back.
    func bottlesDidChange(logged: UUID? = nil) async {
        await withBackgroundTime("Newbee bottle") {
            await reminders.reschedule()
            await sessionManager.bottlesDidChange(logged: logged)
        }
    }

    /// The sleep timer started, ended or was edited: moves the wake-up reminder, then the Live
    /// Activity.
    func sleepDidChange() async {
        await withBackgroundTime("Newbee sleep") {
            await reminders.reschedule()
            await sleepActivity?.sync()
        }
    }

    /// The store changed without going through `sleepLog` (iCloud, "Delete all data"), or the app
    /// came forward: re-reads the running sleep first.
    func sleepDidReload() async {
        sleepLog.reload()
        await sleepDidChange()
    }

    /// Runs `work`, asking iOS for a little time so it finishes even if the app goes to the
    /// background meanwhile (the parent locks the phone right after saving), or was only woken
    /// in the background for it.
    func withBackgroundTime(_ name: String, _ work: () async -> Void) async {
        let time = BackgroundTime(name)
        await work()
        time.end()
    }

    /// Routes Lock Screen and Dynamic Island buttons to `sessionManager`, then iCloud. Called from
    /// `NewbeeApp.init`, which runs even when iOS launches the app in the background just to
    /// perform a Live Activity intent (a view `.task` might never run then).
    func registerLiveActivityIntents() {
        LiveActivityIntentRouter.register(liveActivityButtons)
        SleepActivityIntentRouter.register(self)
    }
}

/// "Woke up" on the sleep Live Activity.
extension AppDependencies: SleepActivityCommandHandling {
    func wakeUp(sleepID: UUID) async {
        // A failed save leaves the timer running, and the activity stays with it.
        _ = try? sleepLog.wake(id: sleepID)
        await sleepDidChange()
        // The button may be all iOS woke the app for: the change goes to iCloud before it returns.
        cloudEngine?.sendBeforeSuspending()
    }
}
