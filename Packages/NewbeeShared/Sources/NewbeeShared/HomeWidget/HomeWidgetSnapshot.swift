import Foundation
import NewbeeKit

/// What the Home Screen widget shows, written by the app and read by the widget extension
/// (docs/LIVE_ACTIVITIES.md §10).
///
/// The widget can't open the feeding store (its schema lives in the app), so the app saves this
/// small summary to the App Group every time the Live Activity is synced, which already happens
/// after every feed change and every relevant Settings change, then asks WidgetKit to reload.
///
/// The feed itself is the same `ContentState` the Live Activity draws, so the widget's times
/// tick on their own (`Text(timerInterval:)` and relative dates) without timeline updates.
public struct HomeWidgetSnapshot: Codable, Hashable, Sendable {
    /// The app's Appearance setting. `system` follows the Home Screen.
    public enum Appearance: String, Codable, Hashable, Sendable {
        case system, light, dark
    }

    /// The running or paused feed, or else the latest finished feed (breast or bottle) to count
    /// from. `nil` before any feed is logged.
    public var state: FeedingActivityAttributes.ContentState?
    /// The side the app suggests for the next breastfeed (Settings' "Suggested starting side").
    public var suggestedSide: Side
    /// The baby's name, trimmed; empty when none is set.
    public var babyName: String
    public var theme: NBTheme
    public var appearance: Appearance

    public init(
        state: FeedingActivityAttributes.ContentState?,
        suggestedSide: Side = .left,
        babyName: String = "",
        theme: NBTheme = .standard,
        appearance: Appearance = .system
    ) {
        self.state = state
        self.suggestedSide = suggestedSide
        self.babyName = babyName
        self.theme = theme
        self.appearance = appearance
    }

    /// Before the app has written anything (first install) or when the file can't be read.
    public static let empty = HomeWidgetSnapshot(state: nil)

    /// WidgetKit's kind for the feeding widget; the app reloads timelines of this kind.
    public static let widgetKind = "NewbeeFeedingWidget"

    /// Whether a feed is running or paused (not just counting since the last one).
    public var isFeedOpen: Bool {
        guard let state else { return false }
        return state.status != .ended
    }

    /// The widget's content for the same inputs the Live Activity gets.
    ///
    /// - Parameters:
    ///   - snapshot: The running or paused feed, else the last finished breastfeed, else `nil`.
    ///   - lastBottle: The most recent bottle, used only when no feed is running.
    ///   - countFrom: Settings' "Count from".
    ///   - startingSide: Settings' "Suggested starting side".
    public static func make(
        snapshot: SessionSnapshot?,
        lastBottle: BottleEntry?,
        babyName: String,
        countFrom: ReminderSettings.Basis,
        theme: NBTheme,
        appearance: Appearance,
        startingSide: StartingSideSuggestion
    ) -> HomeWidgetSnapshot {
        var state: FeedingActivityAttributes.ContentState?
        if let snapshot, snapshot.status != .completed {
            state = FeedingActivityAttributes.ContentState(snapshot: snapshot)
        } else if let latest = LatestFinishedFeed.of(breast: snapshot, bottle: lastBottle) {
            state = FeedingActivityAttributes.ContentState(latest: latest, lastBreastSide: snapshot?.lastSide)
        }
        state?.countFrom = countFrom
        state?.theme = theme
        let suggested = startingSide.suggestedSide(after: snapshot)
        state?.suggestedSide = suggested
        return HomeWidgetSnapshot(
            state: state,
            suggestedSide: suggested,
            babyName: babyName.trimmingCharacters(in: .whitespacesAndNewlines),
            theme: theme,
            appearance: appearance
        )
    }
}

/// Reads and writes `HomeWidgetSnapshot` as a small JSON file.
public struct HomeWidgetStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// The saved snapshot, or `nil` when there is none or it can't be read.
    public func load() -> HomeWidgetSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? Self.decoder.decode(HomeWidgetSnapshot.self, from: data)
    }

    /// Saves `snapshot`. Returns whether the file changed, so the app only reloads the widget
    /// when there is something new to draw (reloads from the background count against a budget).
    @discardableResult
    public func save(_ snapshot: HomeWidgetSnapshot) -> Bool {
        guard let data = try? Self.encoder.encode(snapshot) else { return false }
        if let existing = try? Data(contentsOf: url), existing == data { return false }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        // Stable bytes, so `save` can tell when nothing changed.
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    private static let decoder = JSONDecoder()

    #if canImport(Darwin)
    /// `<App Group>/Library/Application Support/HomeWidget/snapshot.json`, read from the
    /// `NewbeeAppGroup` Info.plist key that both the app and the extension carry. `nil` without
    /// an App Group (a build without the entitlement).
    public static var appGroup: HomeWidgetStore? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "NewbeeAppGroup") as? String, !group.isEmpty,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { return nil }
        let url = container
            .appending(path: "Library/Application Support/HomeWidget", directoryHint: .isDirectory)
            .appending(path: "snapshot.json")
        return HomeWidgetStore(url: url)
    }
    #endif
}
