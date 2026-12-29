import NewbeeShared
import SwiftData
import SwiftUI

/// Four-tab navigation (docs/UX_SPEC.md §1): Home, History (list and calendar), Insights and
/// Settings, plus the global feeding UI: the Active Session Pill above the tab bar, the
/// full-screen timer, the recovery sheet and the undo toast.
struct RootView: View {
    enum TabID: Hashable {
        case home, history, insights, settings
    }

    /// `nil` only when no session manager is available (Release builds before integration).
    let sessionModel: FeedingSessionUIModel?
    /// Log Bottle sheet and its undo toast; `nil` in previews that don't need it.
    let bottleModel: BottleLogUIModel?
    /// Log Pumping sheet and its undo toast; `nil` in previews that don't need it.
    let pumpModel: PumpLogUIModel?
    /// The sleep timer on Home, its sheet and its undo toast; `nil` in previews that don't need it.
    let sleepModel: SleepUIModel?

    @State private var selection: TabID = .home
    /// Appearance (System / Light / Dark) from Settings.
    @Environment(AppPreferences.self) private var preferences: AppPreferences?

    init(
        sessionModel: FeedingSessionUIModel? = nil,
        bottleModel: BottleLogUIModel? = nil,
        pumpModel: PumpLogUIModel? = nil,
        sleepModel: SleepUIModel? = nil
    ) {
        self.sessionModel = sessionModel
        self.bottleModel = bottleModel
        self.pumpModel = pumpModel
        self.sleepModel = sleepModel
    }

    var body: some View {
        // `.tabItem` + `.tag`; the iOS 18 `Tab` API is now available but not adopted yet.
        TabView(selection: $selection) {
            NavigationStack { DashboardView() }
                .tabChrome(sessionModel, bottleModel, pumpModel, sleepModel)
                .tabItem { Label("Home", systemImage: "house") }
                .tag(TabID.home)
            NavigationStack { HistoryView() }
                .tabChrome(sessionModel, bottleModel, pumpModel, sleepModel)
                .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
                .tag(TabID.history)
            NavigationStack { InsightsView() }
                .tabChrome(sessionModel, bottleModel, pumpModel, sleepModel)
                .tabItem { Label("Insights", systemImage: "chart.bar") }
                .tag(TabID.insights)
            NavigationStack { SettingsView() }
                .tabChrome(sessionModel, bottleModel, pumpModel, sleepModel)
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(TabID.settings)
        }
        // The design tokens read the color theme as they draw (`NBTheme.current` is observed),
        // so a new theme redraws every screen in place, keeping open pages and scroll positions.
        .tint(NBColor.accent)
        // First launch only (docs/UX_SPEC.md §3.1).
        .onboardingPresentation()
        .preferredColorScheme(preferences?.appearance.colorScheme)
        // The "+" on the Live Activity's since-last-feed count, and the Home Screen widget.
        .onOpenURL { url in
            handleLink(url)
        }
        .environment(sessionModel)
        .environment(bottleModel)
        .environment(pumpModel)
        .environment(sleepModel)
        .modifier(FeedingPresentation(model: sessionModel))
        .bottleLogPresentation(bottleModel)
        .pumpLogPresentation(pumpModel)
        .sleepPresentation(sleepModel)
        .sharingNoticePresentation()
    }
}

extension RootView {
    /// A `newbee://` link: the Live Activity's "+" and a tap on the Home Screen widget. Each one
    /// lands on Home, under the timer when it opens one.
    func handleLink(_ url: URL) {
        guard let destination = NewbeeLink.destination(of: url) else { return }
        selection = .home
        switch destination {
        case .home:
            break
        case .timer:
            sessionModel?.openTimer()
        }
    }
}

private extension View {
    /// Per-tab bottom chrome: the undo toasts float just above the Active Session Pill, which
    /// sits just above the tab bar. Hosting the toasts inside each tab (not over the whole
    /// TabView) keeps them from covering the tab bar for their 6 seconds.
    func tabChrome(
        _ sessionModel: FeedingSessionUIModel?, _ bottleModel: BottleLogUIModel?, _ pumpModel: PumpLogUIModel?, _ sleepModel: SleepUIModel?
    ) -> some View {
        modifier(FeedingToastHost(model: sessionModel))
            .bottleToastHost(bottleModel)
            .pumpToastHost(pumpModel)
            .sleepToastHost(sleepModel)
            .activeSessionPillInset(sessionModel)
    }
}

private struct FeedingToastHost: ViewModifier {
    let model: FeedingSessionUIModel?

    func body(content: Content) -> some View {
        if let model {
            content.undoToastHost(model)
        } else {
            content
        }
    }
}

/// Presents the timer cover, recovery sheet, haptics and errors for the whole app.
private struct FeedingPresentation: ViewModifier {
    let model: FeedingSessionUIModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if let model {
            content
                .animation(reduceMotion ? nil : .nbState, value: model.activeSession?.id)
                .sensoryFeedback(trigger: model.feedback) { _, event in
                    // While the timer is up it plays its own feedback.
                    model.isTimerPresented ? nil : event?.sensoryFeedback
                }
                .fullScreenCover(isPresented: Binding(get: { model.isTimerPresented }, set: { model.isTimerPresented = $0 })) {
                    BreastfeedingTimerView(model: model)
                }
                .sheet(item: Binding(get: { model.isTimerPresented ? nil : model.recoveryPrompt }, set: { _ in })) { prompt in
                    RecoverySheet(prompt: prompt, model: model)
                }
                .feedingErrorAlert(model)
        } else {
            content
        }
    }
}

/// Shown if the database can't be opened. Never silently resets data.
struct StoreErrorView: View {
    let error: Error?

    var body: some View {
        ContentUnavailableView {
            Label("Couldn't open your feeding data", systemImage: "exclamationmark.triangle")
        } description: {
            Text(error?.localizedDescription ?? "Unknown error.")
            Text("Your data has not been deleted. Try restarting the app.")
        }
    }
}

#Preview("Idle") {
    RootView(
        sessionModel: FeedingSessionUIModel(controller: PreviewSessionController.idleFixture()),
        bottleModel: .preview(),
        pumpModel: .preview(),
        sleepModel: .preview()
    )
        .modelContainer(try! PersistenceController.makeContainer(.inMemory))
}

#Preview("Feeding in progress") {
    RootView(sessionModel: FeedingSessionUIModel(controller: PreviewSessionController.activeFixture()))
        .modelContainer(try! PersistenceController.makeContainer(.inMemory))
}

#Preview("Forgotten timer") {
    RootView(sessionModel: FeedingSessionUIModel(controller: PreviewSessionController.recoveryFixture()))
        .modelContainer(try! PersistenceController.makeContainer(.inMemory))
}
