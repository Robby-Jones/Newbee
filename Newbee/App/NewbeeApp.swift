import Foundation
import NewbeeKit
import SwiftData
import SwiftUI
import UIKit
import UserNotifications

@main
struct NewbeeApp: App {
    /// Only for what SwiftUI has no hook for: an accepted invitation to a shared log.
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let dependencies = AppDependencies.shared
    @State private var sessionModel = NewbeeApp.makeSessionModel()
    @State private var bottleModel = BottleLogUIModel(
        log: AppDependencies.shared.bottleLog,
        preferences: AppDependencies.shared.preferences,
        // A bottle counts as the last feed for reminders and the Live Activity's count. A newly
        // logged bottle that is the latest feed brings the Live Activity back if it was swiped
        // away or expired.
        onChange: { logged in
            Task { await AppDependencies.shared.bottlesDidChange(logged: logged) }
        }
    )
    @State private var pumpModel = PumpLogUIModel(
        log: AppDependencies.shared.pumpLog,
        preferences: AppDependencies.shared.preferences
    )
    @State private var sleepModel = SleepUIModel(
        log: AppDependencies.shared.sleepLog,
        onChange: { Task { await AppDependencies.shared.sleepDidChange() } },
        onRefresh: { await AppDependencies.shared.sleepActivity?.refresh() }
    )
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Before any scene exists: Live Activity intents can launch the app in the background.
        dependencies.registerLiveActivityIntents()
        // Also before any scene: iOS can launch the app in the background to deliver iCloud changes.
        dependencies.startCloudSync()
        // Reminders show as banners while the app is open, too.
        UNUserNotificationCenter.current().delegate = ForegroundNotificationPresenter.shared
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let page = LiveActivityReviewGallery.requestedPage {
                LiveActivityReviewGallery(page: page)
            } else {
                appContent
            }
            #else
            appContent
            #endif
        }
    }

    @ViewBuilder
    private var appContent: some View {
        if let container = dependencies.modelContainer {
            let recovery = dependencies.recovery
            RootView(sessionModel: sessionModel, bottleModel: bottleModel, pumpModel: pumpModel, sleepModel: sleepModel)
                .modelContainer(container)
                .environment(dependencies.preferences)
                .environment(dependencies.reminders)
                .environment(dependencies.babyPhoto)
                .environment(dependencies.cloudSync)
                .environment(dependencies.cloudSyncSwitch)
                .environment(dependencies.cloudSharing)
                .environment(dependencies.nightShift)
                .environment(\.dataManagement, DataManagementActions(dependencies: dependencies))
                // Restore any session interrupted by termination, reboot or a clock change
                // (docs/TIMER_ENGINE.md §5). Reconciling is idempotent, so overlapping
                // triggers are harmless.
                .task { await recovery.reconcile() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        Task { await recovery.reconcile() }
                        // Today's bottle and pumping totals roll over at midnight.
                        bottleModel.refresh()
                        pumpModel.refresh()
                        // Picks up permission changes made in iOS Settings, and starts the sleep
                        // Live Activity if iOS couldn't in the background.
                        Task { await dependencies.sleepDidReload() }
                        // Looks for the other phone's changes, in case a push was missed.
                        dependencies.cloudEngine?.appBecameActive()
                    } else if phase == .background {
                        // Sends what was just logged before iOS suspends the app.
                        dependencies.cloudEngine?.sendBeforeSuspending()
                        // Picks up a new baby name on the Home Screen widget.
                        dependencies.homeWidget?.settingsDidChange()
                    }
                }
                // Re-draws the since-last-feed count from the newly chosen start or end.
                .onChange(of: dependencies.preferences.reminders.basis) {
                    Task { await dependencies.sessionManager.reload() }
                }
                // Re-draws the Lock Screen Live Activities in the newly chosen color theme.
                .onChange(of: dependencies.preferences.colorTheme) {
                    Task {
                        await dependencies.sessionManager.reload()
                        await dependencies.sleepDidChange()
                    }
                }
                // Settings → Appearance → Mode: the Home Screen widget follows it.
                .onChange(of: dependencies.preferences.appearance) {
                    dependencies.homeWidget?.settingsDidChange()
                }
                // Settings → Appearance → Live Activity: re-draws them in the newly picked color.
                .onChange(of: dependencies.preferences.liveActivityColor) {
                    Task {
                        await dependencies.sessionManager.reload()
                        await dependencies.sleepDidChange()
                    }
                }
                // Settings → Notifications → Wake-up reminder.
                .onChange(of: dependencies.preferences.wakeUpReminder) {
                    Task { await dependencies.sleepDidChange() }
                }
                // The sleep Live Activity shows the reminder's time only while it can fire.
                .onChange(of: dependencies.reminders.permission) {
                    Task { await dependencies.sleepDidChange() }
                }
                // Settings → Appearance → Live Activity → Island icon.
                .onChange(of: dependencies.preferences.islandIcon) {
                    Task { await dependencies.sessionManager.reload() }
                }
                // Settings' "Suggested starting side", here or from another device: the Timer and
                // Home follow it at once, and the reload re-tints the Live Activity.
                .onChange(of: dependencies.preferences.startingSide) {
                    dependencies.sessionManager.startingSide = dependencies.preferences.startingSide
                    Task { await dependencies.sessionManager.reload() }
                }
                // Feeds from another device can change today's bottle and pumping totals.
                .onChange(of: dependencies.cloudSync.importCount) {
                    bottleModel.refresh()
                    pumpModel.refresh()
                }
                // Reminder settings changed on another device.
                .onChange(of: dependencies.preferences.cloudChangeCount) {
                    Task { await dependencies.sleepDidChange() }
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSSystemClockDidChange)) { _ in
                    Task { await recovery.reconcile() }
                }
        } else {
            StoreErrorView(error: dependencies.storeError)
        }
    }

    /// The timer UI drives the shared `FeedingSessionManager`, the same instance Live Activity
    /// intents use. UI tests (`-uiTesting`) get it on an in-memory store.
    private static func makeSessionModel() -> FeedingSessionUIModel? {
        FeedingSessionUIModel(controller: AppDependencies.shared.sessionManager)
    }
}
