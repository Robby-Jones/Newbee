# Newbee: Live Activities & Dynamic Island Plan

Status: **Draft for approval** · Deliverable 12

## 1. Platform facts this plan relies on

Re-verify each item against current Apple docs and on device in Phase 5.

| Fact | Impact |
|---|---|
| ActivityKit Live Activities: iOS 16.1+. **Interactive buttons/toggles via App Intents: iOS 17+.** | Our iOS 18 floor gets full interactivity. |
| Dynamic Island exists only on iPhone 14 Pro and later. | Others get the Lock Screen presentation and a banner on update with an alert. |
| `Activity.request` generally must be called while the app is in the **foreground** (push-to-start is 17.2+ and needs a server). | Sessions started in-app are fine. Starting from Siri or a Control (future) needs checking: `LiveActivityIntent` should allow it. |
| `LiveActivityIntent.perform()` runs **in the app's process** (launched in the background if needed), even when the button lives in the widget extension. | Intents can use the same `FeedingSessionManager` and SwiftData store. The intent type must be compiled into both the app and extension targets. |
| A Live Activity can be active for **up to 8 hours**. After it ends it can stay on the Lock Screen for up to 4 hours (12 h total). | Forgotten timers will outlive the activity; handled in §6. The since-last-feed count shares the feed's activity, so a gap longer than about 8 h outlives it too (§3.5). |
| `ContentState` payload limit is about 4 KB. | Ours is around 150 bytes. |
| Widget views can't run timers or code over time, but `Text(timerInterval:pauseTime:countsDown:showsHours:)` and `Text(_:style: .timer)` render live-ticking text driven by the system. | This is how the timer progresses with zero updates. |
| Update budget: local updates are not strictly rate-limited like push, but should be sparing. | We update only on state changes (start, switch, pause, resume, end). |
| `staleDate` marks content as outdated; `context.isStale` is readable in views. | Used as a safety net for long sessions. |
| Behavior after force-quit and device restart is **not guaranteed** by docs. | Must be validated on device; reconciliation covers both outcomes. |

## 2. Shared model (`NewbeeShared`)

```swift
struct FeedingActivityAttributes: ActivityAttributes {
    // Static: identity + stable info
    var sessionID: UUID
    var babyName: String          // the profile's name, under the avatar; "" → none
    var schemaVersion: Int = 1    // versioned for forward-compat

    struct ContentState: Codable, Hashable {
        var status: Status              // .active, .paused, .ended
        var currentSide: Side           // active side, or last side while paused
        var sessionStart: Date
        var currentSegmentStart: Date?  // nil when paused/ended
        var leftAccumulated: TimeInterval   // closed segments only
        var rightAccumulated: TimeInterval  // closed segments only
        var pausedAt: Date?
        var revision: Int
        // Derived helpers (computed, not encoded):
        // runningSideStart  = currentSegmentStart − accumulated(currentSide)
        // runningTotalStart = currentSegmentStart − (left + right)
    }
}
```

Mapping comes from `SessionSnapshot` in one pure function (`ContentState(snapshot:)`), so it's unit-testable.

**The live-ticking trick:** for the active side, render `Text(timerInterval: runningSideStart...Date.distantFuture, countsDown: false)`. The system advances it, and because the start is shifted back by the already-accumulated time, it shows *total* time on that side. The total timer uses `runningTotalStart`. The inactive side is a static formatted duration. When paused, every value is static (`Text(Duration.seconds(x), format: .time(pattern: .minuteSecond))`) and `pauseTime` is set.

## 3. Presentations

Colors and typography come from the shared design tokens so the Live Activity matches the in-app timer. **Left = lavender**, **Right = teal**; always paired with the letters "L"/"R".

### 3.1 Lock Screen / banner
Mirrors the expanded Dynamic Island (§3.2) so the activity reads and works the same everywhere. The
side pills and controls are one shared view (`ActivitySidesAndControls`). Minimal by design
(revised 2026-11-07): one line of information, then the controls.
```
┌──────────────────────────────────────────────────────────┐
│ 18:42                                       Feeding 💧   │
│                                                          │
│  [   L 12:05   ]  [   R 6:37   ]      (⏸)      (■)      │
└──────────────────────────────────────────────────────────┘
```
- Header: the total on the left (dimmed when paused) and a quiet status with a glyph on the right
  ("Feeding", "Paused", "Since last feed", or "Still feeding?" when stale).
- Side pills: each shows its own time. The running side is filled with its color; the other is a
  tint. Each pill is a `SwitchSideIntent` for its side: tapping the other side switches (or resumes
  on it when paused); tapping the running side changes nothing, because the intent targets a state.
- `PauseIntent` / `ResumeIntent` in one round slot that flips, then `EndIntent`. **End** is the only
  control in the destructive color and sits last with extra space before it, so it isn't hit by
  accident.
- Since last feed (after End), modeled on Huckleberry's (2026-11-19), see §3.5:
  ```
  ┌──────────────────────────────────────────────────────────┐
  │  (photo)🐝        28 min, 30 sec ago                      │
  │                 Last fed: 10:33 PM              ( + )    │
  │   Millie           (🍼) 1 oz                              │
  └──────────────────────────────────────────────────────────┘
  ```
  The baby's photo (or a rose circle with the name's initial; the bee alone with no name) with a
  tiny bee on its corner and the name underneath; a live relative line, the bold "Last fed" time
  and the feed (a bottle and its amount, or the breastfeeding icon in the side's color and "L 12m · R 9m"); one
  round indigo **+** on the right that opens the app on Home (`Link` to `NewbeeLink.home`,
  `newbee://home`; the whole activity has the same `widgetURL`). `SinceLastFeedActivityContent`
  lives in `LiveActivityIntents/` so the app can draw it for review screenshots
  (`LiveActivityReviewGallery`, `-liveActivityReview`).
- **Always dark (2026-11-19).** A black card (`activityBackgroundTint`) in the dark color scheme,
  whatever the phone's or the app's appearance; the app's Light / Dark setting no longer reaches
  the activity (`ContentState.appearance` was removed; older content's key is ignored). Text uses
  fixed values (`ActivityPalette`), never the system's `.primary` / `.secondary`:
  on device those were drawn for the opposite appearance from the card, which hid the big number.
  Side text uses `ActivityPalette.sideInk` for AA contrast on its tint. The Dynamic Island uses
  fixed white / gray text (`IslandColor`).
- **Color themes.** With Settings' Color set to anything but Indigo, the Lock Screen card is a
  soft tint of that color instead of black (`ActivityPalette.lockScreen`: `blush` for Pink,
  `tinted(…)` for the others; light color scheme, dark text, all AA on the card). The theme
  travels in the content (`ContentState.theme`, `nil` for the standard theme), so picking another
  theme updates the activity (`NewbeeApp` reloads the session manager). The Dynamic Island stays
  black (`ActivityPalette.night`) in every theme.
- **Live Activity color.** Settings → Appearance → Live Activity picks the card apart from the
  theme (`LiveActivityColor`: Match app theme, Black, or a light or dark card per theme color).
  It travels as `ContentState.cardColor` (a string such as `"dark.sage"`; `nil` for Match, so
  content stays as older builds sent it, and an unknown value reads as Match). The widget draws
  `ActivityPalette.lockScreen(for:)` on the Lock Screen and `ActivityPalette.island(for:)` in the
  expanded island: black, with the "+" and Pause from the same color's dark card. A change
  reloads the session manager, like the theme.
- **Solid card.** On device (2026-11-21) iOS drew `activityBackgroundTint` see-through over the
  wallpaper, so a light blush card showed as hot pink with the wallpaper behind it. The Lock
  Screen view now also paints `palette.background` behind its content, edge to edge, so the card
  is the color the palette and Settings' preview show.
- **Photo.** The widget can't open the store, so the app keeps an 84 px square JPEG copy (at most
  4 KB) of the profile photo in the App Group (`LiveActivityAvatar`, `Library/Caches/LiveActivity/avatar.jpg`).
  **Keep it tiny:** iOS doesn't show the activity at all when an image in it is too large. A
  192 px copy left Refresh with a checkmark and nothing on the Lock Screen or island (2026-11-19);
  the widget also ignores a file over the limit. The copy is
  written by `BabyPhotoStore` on save, remove and reload. The activity reads it when drawn, so a
  new photo shows from the activity's next update. The name comes from the profile when the
  activity is requested (`LiveActivityCoordinator.babyName`).

### 3.2 Dynamic Island: expanded
- **Bottom only.** The island draws the Lock Screen's own layouts (`ActivityFeedingContent`,
  `SinceLastFeedActivityContent`) in its bottom region at a smaller scale
  (`ActivityLayoutStyle.island`: total 28 pt; `SinceLastFeedActivityStyle.island`: avatar and + 48 pt,
  "Last fed" 22 pt), in fixed white / gray text.
- **Why not leading / trailing:** the regions beside the camera are only about 100 pt wide. With the
  status and clock there, a device showed "Since last…" and "1:00:…" (2026-11-08). The bottom
  region spans the island's full width.
- Live timer text takes all the width it's offered, so every clock gets a cap of 5× its font
  size (`ActivityLayoutStyle.timerWidth`), which fits "12:05:00".

### 3.3 Dynamic Island: compact
- **Leading:** side badge "L" (tinted circle).
- **Trailing:** total timer, live, monospaced, capped at 50 pt ("45:12") or 64 pt past an hour and
  for the time since the last feed ("1:02:03"), so it doesn't push the island wide. When paused:
  "⏸" + static time. Once ended: Settings' island icon leading (`IslandIconView`: the tiny bee by default, or the baby photo, the last feed's icon, or the clock) and the time since the last feed trailing.

### 3.4 Dynamic Island: minimal
- Tinted circle with a tiny bottle/drop glyph, tinted by the active side. A paused state uses a hollow ring.

### 3.5 Since last feed (after End)
- On End, from the Lock Screen or in the app, the **same activity stays** and updates to `.ended`:
  it shows how long ago and when the last feed was, from the feed's start or end per Settings'
  **Count from** (`ContentState.countFrom`, `sinceLastFeedStart`), and what it was (L/R times or
  the bottle amount). There is no Undo on the activity any more (removed with this change);
  Undo on the in-app "Feed saved" summary covers an End tapped by mistake, and puts the feed back on the activity, paused.
- On the Lock Screen and expanded island the count is a live relative date the system ticks,
  "28 min, 30 sec ago", then "1 hr, 5 min ago" past an hour (`Text(_:style: .relative)`), with the
  fixed "Last fed: 10:33 PM" under it. The compact island keeps a stopwatch with seconds: "4:12",
  then "2:15:03" (`SinceLastFeedText`, the same `Text(timerInterval:)` as the side pills and the
  total, which draws correctly on the Lock Screen).
  - **Why not `hh:mm`:** iOS has no live format that shows hours and minutes as digits without
    seconds (`SystemFormatStyle.Stopwatch` switches to words like "1 hour, 23 minutes" at minute
    precision). Two builds drew a clock with seconds and clipped them off; both looked right in
    simulator tests but drew shifted on a real Lock Screen (")0:04:"), because the system lays out a
    live date text at its own width and position. Don't retry clipping.
  - A true `hh:mm` would need the activity updated every minute, which only a push server can do
    while the app isn't running (ActivityKit push updates). Not built: Newbee has no server.
  - The content's `staleDate` is the one-hour mark (a harmless redraw); "Still feeding?" never
    shows in this state.
- **Count from.** One setting (Settings → Time since last feed, stored as `reminder.basis`) for
  Home's "Time since last feed", this count and feeding reminders. The coordinator reads it at
  every sync, and a change re-syncs (`NewbeeApp`), so the activity redraws at
  once. `nil` in content means the end (older builds); a bottle counts from its start or end the
  same way.
- **Bottles count too.** The count runs from the latest feed of either kind, by start time, with
  a breastfeed winning a tie (`LatestFinishedFeed`, the same rule reminders use). A bottle that
  ends later than the last breastfeed only takes over if it also *started* later; a bottle logged
  now with an earlier time doesn't. For a bottle, `ContentState.lastBottle` holds the amount, the
  footnote reads "Last feed bottle 90 mL · ended 3:40 PM" ("at" when no duration was entered), and
  `currentSide` stays the last breastfeed's side.
- The manager syncs `activeSession ?? lastCompletedSession` plus the latest bottle, so every
  foreground keeps the count right. Logging, editing, deleting or undoing a bottle calls
  `manager.bottlesDidChange(logged:)` (from the bottle model's `onChange`). Adding, editing or deleting
  the latest feed of either kind moves the count to whichever feed is now the latest; discarding a
  running feed goes back to counting from the previous one. A bottle never changes a running feed.
- **+** opens the app on Home (`RootView.onOpenURL`) to start or log the next feed there. (Start
  Left / Right buttons on the activity were replaced by it, so the count is the focus.)
- **Time limit.** ActivityKit ends an activity 8 h after it was requested, then may leave it on
  the Lock Screen up to 4 h more. To get the most out of that window:
  - Every new feed requests a **fresh** activity (a new 8 h window) and only then ends the old
    since-last-feed one (`LiveActivityAction.request(..., replacing:)`), so there's no gap.
  - If iOS refuses the request (the app is in the background, e.g. relaunched by an intent), the
    coordinator updates the old activity to the new feed instead, so the parent keeps it. Its
    content then names the new session (`ContentState.sessionID`), so its buttons act on the new
    feed; it keeps the old activity's remaining time.
  - Opening the app doesn't bring back an activity the parent swiped away or one that hit the
    limit (`LiveActivitySyncMode.update`). What does:
    - starting a feed (always a fresh request);
    - entering a feed that is now the latest: a new bottle (`bottlesDidChange(logged:)`) or a
      breastfeed added by hand (`manager.addFeed(_:)`), which sync with `.show`. One entered for
      earlier than the latest feed doesn't. Edits, deletes and undo never bring it back;
    - Settings → Live Activities → **Refresh Live Activity** (`manager.refreshLiveActivity()`,
      `.refresh`): a fresh request for the running feed or the count, replacing whatever is
      showing, even after a swipe. It returns a `LiveActivityRefreshResult`: about a second
      after a successful request the coordinator checks the new activity is still running (iOS
      drops one it can't draw without an error), and Settings shows a checkmark for 2 s, or a
      warning with iOS's reason, before the refresh icon comes back.
  - The count's stale date is the one-hour mark; once that has passed, a request or update uses
    now + 8 h instead, so a refresh long after a feed never asks for already-stale content.
  - Typical newborn gaps (2–4 h) fit easily. A gap over about 8 h minus the feed's length (a long
    night) outlives the activity: the system ends it, and it may stay up to 4 h more with the
    count still drawn. It is replaced at the next feed.

### 3.6 CarPlay and Apple Watch (small family)
- iOS 26 and later forwards Live Activities to the **CarPlay Dashboard** (or a banner at the bottom
  when the Dashboard isn't showing). The Apple Watch Smart Stack (iOS 18 / watchOS 11) uses the
  same `ActivityFamily.small`, and a view can't tell the two apart. Without a small layout both
  show only the island's compact leading and trailing pieces.
- `FeedingLiveActivity` adds `.supplementalActivityFamilies([.small])`; `FeedingActivityView`
  reads `\.activityFamily` and draws `SmallActivityContent` (`LiveActivityIntents/`, so the
  review gallery draws the same view). iOS 18 is the app's minimum, so no availability check:
  iOS 18–25 just never shows it in CarPlay.
- Robby's picks (2026-11-29): both states; while feeding the running side's L/R badge (ring when
  paused), the big total and "Feeding on left" / "Paused" / "Still feeding?"; after End the baby
  photo with the bee, "28 min, 30 sec ago" and "Last fed: 10:33 PM" (no feed detail line);
  always black with the Live Activity color's accents (`ActivityPalette.island`), like the island.
- **Nothing to tap.** CarPlay Live Activities aren't interactive (Apple, WWDC25 "Turbocharge your
  app for CarPlay"), so the small layout has no side pills, Pause, End or "+". No CarPlay
  entitlement or CarPlay app is needed.
- Test with Xcode's CarPlay Simulator (Additional Tools for Xcode) or a car. iOS 26.0.x could leave
  old text under new text in CarPlay while the phone's screen was off; fixed in 26.1.

## 4. App Intents

| Intent | Params | Behavior |
|---|---|---|
| `SwitchSideIntent: LiveActivityIntent` | `sessionID`, `side` | `manager.switch(to:)` (works from paused too = resume on side) |
| `PauseIntent` | `sessionID` | `manager.pause()` |
| `ResumeIntent` | `sessionID` | `manager.resume()` |
| `EndSessionIntent` | `sessionID` | `manager.end()` |
| *(future)* Siri/Shortcuts/Control start | `side` | Not built; the since-last-feed "+" opens the app instead (§3.5). |

All `perform()`s are `@MainActor` and go through the single `FeedingSessionManager` (from `AppDependencies.shared`, created lazily if the app was launched just for the intent). They return `.result()` after the manager has saved **and** awaited `activity.update`.
- Unknown or old `sessionID` → no-op + end that stale activity.
- Duplicate invocation → engine no-op (target-state commands, §3 of `TIMER_ENGINE.md`).

## 5. `LiveActivityCoordinator`

```swift
@MainActor final class LiveActivityCoordinator {
    func sync(_ snapshot: SessionSnapshot?) async   // the only entry point
}
```
`sync` makes the system match the snapshot:
- snapshot active/paused and no activity for its id → `Activity.request(attributes:content:pushType: nil)` (only if `ActivityAuthorizationInfo().areActivitiesEnabled`, otherwise record "disabled" for a gentle in-app hint).
- activity exists and `content.state.revision < snapshot.revision` → `update(ActivityContent(state:, staleDate: segmentStart (or pausedAt) + the "still feeding?" threshold))`.
- snapshot completed or nil → `end(finalContent, dismissalPolicy:)` for every activity of ours.
- any activity whose `sessionID` ≠ active session → end it immediately.
- Observes `activity.activityStateUpdates`: if the user dismissed it (`.dismissed`) while the session is active, respect that until the next state change (don't fight the user).
- Observes `ActivityAuthorizationInfo().activityEnablementUpdates` to refresh the Settings hint.

## 6. Synchronization and recovery

Order of truth: **SwiftData → manager snapshot → Live Activity**. Never the reverse.

On launch and every foreground (`RecoveryCoordinator`):
1. Reconcile data (see `TIMER_ENGINE.md` §5).
2. `await liveActivity.sync(activeSnapshot ?? lastCompletedSnapshot)`. This covers:
   - App killed, activity still shown → revision equal → nothing to do (or update if behind).
   - Device rebooted, activity gone → re-request (foreground).
   - 8-hour expiry while still feeding → re-request + recovery sheet ("still feeding?").
   - Activity for a session deleted from another screen → ended.
   - Two activities (shouldn't happen) → keep the matching one, end the rest.
   - No feed running → the existing activity keeps counting since the last feed; none is requested.

Background gap: if the activity is gone and the app is never opened, nothing can recreate it without a push server (ADR-009). The data is still correct; only the glanceable view is missing. The "still feeding?" local notification covers the main real-world risk.

## 7. Configuration checklist

- [ ] Widget Extension target `NewbeeWidgets` with `ActivityConfiguration(for: FeedingActivityAttributes.self)`
- [ ] `NSSupportsLiveActivities = YES` in the app's Info.plist
- [ ] Intents + attributes compiled into both targets (via `NewbeeShared`)
- [ ] App Group entitlement on both targets
- [ ] Settings screen row: "Live Activities: On / Off in iOS Settings" with deep link
- [ ] Previews for all presentations: `#Preview(as: .dynamicIsland(.expanded), using: attrs) { … } contentStates: { … }` (all 3 island modes + Lock Screen, active/paused/ended, light/dark, large Dynamic Type)

## 8. Implementation map (Phase 5a)

| Piece | Where | Tested by |
|---|---|---|
| `FeedingActivityAttributes` + `ContentState(snapshot:)` mapping | `Packages/NewbeeShared/.../LiveActivity/` | `NewbeeSharedTests` (Linux + CI) |
| `LiveActivityPlanner`: request / update / end decisions for every case in §5–6 | same | `NewbeeSharedTests` |
| `LiveActivityFormat`: static durations and VoiceOver text | same | `NewbeeSharedTests` |
| `LiveActivityCommand`, `LiveActivityCommandHandling`, `LiveActivityIntentRouter` | same | `NewbeeSharedTests` |
| Intents (`SwitchFeedingSideIntent`, `PauseFeedingIntent`, `ResumeFeedingIntent`, `EndFeedingIntent`) and `SinceLastFeedText` | `LiveActivityIntents/`, compiled into **both** targets via `project.yml` | CI build + `SinceLastFeedRenderTests`; device (the Lock Screen draws live text differently) |
| `LiveActivityCoordinator` + `ActivityKitClient` | `Newbee/Core/Services/` | `NewbeeTests/LiveActivity` with a fake client |
| Views + previews for all presentations | `NewbeeWidgets/LiveActivity/` | Xcode previews; device |

Notes:
- The `ActivityAttributes` conformance is an extension under `#if canImport(ActivityKit)`, so the
  struct and its mapping build and test on Linux.
- Intents live in a source folder shared by both targets, not in the `NewbeeShared` package:
  App Intents metadata is extracted per target, and target-membership in both is Apple's
  documented pattern for `LiveActivityIntent`. Their `perform()` only calls
  `LiveActivityIntentRouter`; there is no timing logic outside the session engine.
- `LiveActivityCoordinator.sync(_:)` queues calls so ActivityKit updates never interleave, even
  when several Lock Screen taps arrive at once.
- A parent swiping the activity away (active → dismissed) is remembered per session revision; the
  activity comes back on the next state change, not on the next foreground. The system ending it
  (8-hour limit, reboot) is not treated as a dismissal, so recovery re-requests it.
- Records have three phases: live, ended (still on screen: an activity the system ended at 8 h,
  or an older build's "Feed complete" summary) and dismissed. Whenever a session is active or
  paused, every ended record is removed immediately, so a next feed never leaves two activities
  on the Lock Screen.
- A record's `sessionID` is its content's session (`ContentState.sessionID`), falling back to the
  attributes', because an activity can be carried over to another feed (§3.5).
- `staleDate` is the open segment's start (or the pause) plus the "still feeding?" threshold, so
  the Lock Screen shows "Still feeding? Open Newbee" at the same moment the app would ask. In the
  since-last-feed state it is the one-hour mark instead (§3.5).

Integration wiring (done; see `Newbee/Core/Services/LiveActivityWiring.swift`, `AppDependencies`, `NewbeeApp.init`, tested in `NewbeeTests/LiveActivity/LiveActivityWiringTests.swift`):
1. `FeedingSessionManager` conforms to `LiveActivityCommandHandling` in the app target by
   mapping `LiveActivityCommand` to its `applyRemote(_:sessionID:)`.
2. `LiveActivityCoordinator` conforms to the engine's `LiveActivitySyncing` protocol (its
   `sync(_:)` already matches), and `AppDependencies` uses it instead of the no-op.
3. `NewbeeApp.init` calls `LiveActivityIntentRouter.register(dependencies.sessionManager)`, so
   intents work when iOS launches the app in the background just to run one (not a view `.task`:
   a background launch may never build the view tree).
4. Build the coordinator with `LiveActivityPlanner(staleAfter: RecoveryPolicy().effectiveThreshold)`
   (or the user's configured policy) so the stale hint matches the recovery prompt.

## 9. Device test matrix

To be run on Robby's iPhone. Needs an iPhone 14 Pro or newer for the Dynamic Island, and ideally a non-Pro or older iPhone for the Lock Screen-only path. The full list from guide §5.7 lives in `TESTING.md` §5 with expected results.

## 10. Home Screen widget

The widget extension also hosts the Home Screen widget (`FeedingHomeWidget`, small only; UX in `UX_SPEC.md` §3.12).

- **Data.** The widget can't open the SwiftData store (the schema lives in the app), so the app saves a small summary, `HomeWidgetSnapshot` (NewbeeShared), as JSON in the App Group: `Library/Application Support/HomeWidget/snapshot.json`. It holds the same `ContentState` the Live Activity draws (running or paused feed, else the latest finished breastfeed or bottle), the baby's name, the color theme and the Appearance setting. The baby's photo is the Live Activity's copy (`LiveActivityAvatar`).
- **When it's written.** `HomeWidgetSync` wraps the Live Activity's `LiveActivitySyncing`, so every sync (each saved command, bottle change, relevant Settings change, launch and foreground) saves the summary first, then passes the call on unchanged. It asks WidgetKit to reload only when the file's bytes changed, since background reloads count against a daily budget. The baby's name and Appearance aren't synced through the manager, so the app redraws the widget when Appearance changes and when it goes to the background; a new photo reloads it from `BabyPhotoStore`.
- **Timeline.** One entry with policy `.never`. Every time on the widget ticks by itself (`Text(timerInterval:)` for the running feed and side, a relative date for "2 hr, 15 min ago"), the same way the Live Activity's do.
- **Tap.** The whole widget is one `widgetURL`: `newbee://timer` during a feed, else `newbee://home` (`RootView.handleLink`).
- **No buttons, no medium size.** A first build had a medium size with Left / Right / End as background `LiveActivityIntent`s. On Robby's iPhone (2026-12-06) each tap took 3 to 4 seconds to show, even with `perform()` returning right after the save and optimistic toggles: WidgetKit redraws only after iOS has woken the app's process and the intent returns, and a widget-extension intent can't reach the store or `Activity.activities`. Robby then dropped the medium size and kept the small glance. The manager still reports each change to `HomeWidgetSync` synchronously (`feedsWillSync`), so the widget is current by the time the parent goes back to the Home Screen.
- **Review screenshots.** `-liveActivityReview homeWidgetLight | homeWidgetDark | homeWidgetThemes`, captured by `ReviewScreenshots.testHomeScreenWidget`.

## 11. Sleep timer

The sleep timer has a Live Activity of its own (`SleepLiveActivity`, `SleepActivityAttributes`), so the time since the last feed stays on the Lock Screen while the baby sleeps.

- **Content.** Only dates: when the baby fell asleep, when the wake-up reminder is due, and the card's color. The timer is `Text(timerInterval:)`, so nothing is pushed while it runs. The Lock Screen, the expanded island and the small CarPlay / Watch layout are in `SleepActivityView.swift`, shared with the app for review screenshots.
- **"Time to wake up".** The content's stale date is the reminder time, so iOS redraws the card then without the app running. The notification itself is `ReminderPlanner.wakeUp`.
- **Which one the Dynamic Island shows.** iOS shows the activity with the highest `relevanceScore`, or the one started first when none has a score. `LiveActivityRelevance`: a running feed (100), then sleep (75), then time since the last feed (50). The Lock Screen shows all of them, in that order.
- **Keeping it in step.** `SleepActivityCoordinator.sync()` compares the activities iOS holds with the running sleep (`SleepActivityPlanner`, pure and tested) after every change to the timer, its reminder or the colors, and each time the app comes forward. That last one covers a sleep the other parent started (iOS starts activities only while the app is open) and one past the 8-hour limit. One the parent swiped away stays away until Settings → Refresh Live Activity.
- **Woke up.** `WakeUpIntent` performs in the app's process through `SleepActivityIntentRouter`, saves the sleep, clears the reminder and the activity, and sends the change to iCloud before it returns.
- **Review screenshots.** `ReviewScreenshots.testSleepTimer` (`-liveActivityReview sleep`, `-sleepReview awake | asleep`).
