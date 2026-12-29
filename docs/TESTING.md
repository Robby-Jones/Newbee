# Newbee: Testing Strategy

Status: **Draft for approval** · Deliverable 9

## 1. Pyramid and where each layer runs

| Layer | Framework | Target | Runs on | Who can run it |
|---|---|---|---|---|
| Engine / analytics / CSV unit tests | Swift Testing | `NewbeeKit` package | **Linux** (`swift test`) + macOS CI | Any thread (after installing the Swift Linux toolchain), CI |
| Persistence / recovery / reminders / intent→manager integration | Swift Testing | `NewbeeTests` | iOS Simulator | macOS CI, Robby's Mac |
| UI flows | XCUITest | `NewbeeUITests` | iOS Simulator | macOS CI, Robby's Mac |
| Snapshot-style preview review | Xcode Previews | app + widget | Xcode | Robby's Mac |
| Live Activity, Dynamic Island, lock, reboot, clock | Manual scripted checklist | — | **Physical iPhone** | Robby only |

## 2. Unit tests (NewbeeKit, deterministic with `TestClock`)

- **Engine transitions:** every row of the state table in `TIMER_ENGINE.md` §3, including no-ops and rejections; revision increments; zero-length segment merge.
- **Durations:** the spec example (2:15 L12 → R9 → 2:36 = 21 min); multiple switches; pause gaps excluded from feeding time but included in span.
- **Time edge cases:** crossing midnight; DST spring-forward and fall-back (Europe/London, America/New_York fixtures); time-zone change mid-session; wall-clock jump forward/back within the same boot (detected); reboot (bootID change, not flagged).
- **Recovery decisions:** duplicates, future start, overlong segment, ambiguous data → correct recommendation.
- **Analytics:** feeds/day, rolling 24 h with window clipping, intervals (start-to-start and end-to-start), shortest/longest, L/R averages and distribution, bottle totals by contents, 7/14/30-day ranges, week-over-week deltas, day attribution of midnight-crossing feeds, empty data.
- **Units:** mL↔oz conversion and rounding (1 US fl oz = 29.5735 mL), display vs stored precision.
- **CSV:** header, escaping of notes with commas, quotes, and newlines, time-zone column, stable ordering.
- **ContentState mapping:** snapshot → `ContentState` (active, paused, ended; accumulated sides; shifted start dates).

Target: **≥ 95 % line coverage** on `SessionEngine` and `Analytics`.

## 3. Integration tests (app target, in-memory `ModelContainer`)

- Repository round-trips: session + segments + bottle; cascade delete; invariants rejected on save.
- `FeedingSessionManager` with in-memory store + `TestClock` + **fake** `LiveActivityCoordinator` / `ReminderScheduler` (protocols): every command persists *before* side effects; failure on save causes no side effects.
- Simulated termination: run commands, drop the manager and context, build new ones from the same on-disk store → identical snapshot.
- Recovery on launch with seeded corrupt states.
- Intents: `SwitchSideIntent().perform()` against the manager; duplicate invocations; stale `sessionID`.
- Reminder scheduler: computes the correct trigger date with quiet hours (spanning midnight), basis start/end, disabled, and permission denied. Uses a fake `UNUserNotificationCenter` wrapper.
- Schema migration: V1 fixture store opens with the current plan (once V2 exists).
- Export: CSV file written and readable; PDF renders non-empty with expected page count.
- Sync (docs/ICLOUD_SYNC.md): the merge rules live in NewbeeKit (`SyncTests`: two or three fake phones and a fake iCloud zone, covering edits, deletes, conflicts in both orders, joining a shared log, leaving it, and relaunch). The app target checks the SwiftData side (`SyncStoreTests`: every field survives a round trip, incoming records update feeds in place, CloudKit record coding, the saved sync state) and that `cloudkit/schema.ckdb` declares everything the app writes (`CloudKitSchemaTests`). CloudKit itself is only exercised on real phones (D20 to D30).
- On-Call Shift (docs/NIGHT_SHIFT.md): who is on call, the Home card, the summary and on-call reminders in NewbeeKit (`NightShiftTests`); the store, its sync, the scheduler with a fake AlarmKit client and the wording in the app target (`NightShiftAppTests`).

## 4. UI tests (XCUITest, launch argument `-uiTesting` → in-memory store + fixed clock)

Start feed → switch → pause → resume → end → verify summary; undo end (Undo on the summary, back to the timer paused); log bottle via preset; edit a historical entry's segments; delete with confirm + undo; calendar month navigation and day selection; dashboard updates after a log; history filter; recovery sheet appears with a seeded stale session; Dynamic Type XXXL smoke test of the timer screen.

## 5. Physical device test plan (Robby's iPhone)

Run each case on an **iPhone 14 Pro or later** (Dynamic Island). Where marked †, also run on a non-Dynamic-Island iPhone if one is available. Each row records Pass/Fail plus notes in `docs/CHECKLIST.md`.

| # | Scenario | Expected |
|---|---|---|
| D1 | Start feed in app† | Live Activity appears on Lock Screen and island within 1 s |
| D2 | Lock phone 5 min† | Lock Screen timer kept ticking; matches app on unlock ±1 s |
| D3 | Switch side from Lock Screen ×5 rapidly† | Final side correct; no duplicate segments; app agrees |
| D4 | Pause / resume from island expanded | State and timers frozen and resumed correctly |
| D5 | End from Lock Screen† (and separately, End in the app) | The same activity stays and shows "Since last feed" counting up as a stopwatch ("4:12", later "2:15:03") from the feed's start (Settings → Count from: Start, the default) or from 0:00 (End), large, readable and not cut off at either edge, with one round "+" and a "Last feed L … · R … · ended …" line; session completed in History |
| D5e | Check D1–D5 with the phone in light mode and in dark mode, and with the app's Settings appearance on Light, Dark and System | Every label, timer and button is easy to read; the activity matches the app's setting (after changing it, open the app once) |
| D5a | Leave D5 for over an hour (phone locked, app not opened) | The count goes from 59:59 to 1:00:00 and keeps ticking, not cut off (island compact and expanded too) |
| D5b | After D5: tap Undo in the app, or start the next feed in the app† | Undo puts the feed back on the same activity; a new feed replaces it; only one activity is on the Lock Screen / island |
| D5c | After D5: tap the **+** on the Lock Screen / expanded island | The app opens on Home; start a feed there and the activity shows it, one activity only |
| D5d | After D5: log a bottle now in the app, then edit its time to before the breastfeed, then back, then delete it | Logged: the count restarts from the bottle's end and the line reads "Last feed bottle … · ended …". Moved earlier: back to the breastfeed's count and L/R line. Deleted: back to the breastfeed |
| D5f | During D5: in Settings, switch Count from between Start of last feed and End of last feed, then look at Home and the Lock Screen | Both change straight away: from Start the count includes the feed's length and the line reads "started …"; from End it counts from the end and reads "ended …". Count from is its own section, not under Reminders |
| D5g | After D5: swipe the activity away, open the app (it stays away), then log a bottle with the current time | The count comes back, counting from the bottle. Swipe again and add a past breastfeed later than the bottle: it comes back. Swipe again and add a feed for earlier: it stays away |
| D5h | Swipe the activity away (or during a feed), then Settings → Live Activities → Refresh Live Activity. Try it again more than an hour after the last feed | The refresh icon turns into a spinner, then a checkmark for about 2 seconds, then back to the refresh icon so it can be tapped again. Lock the phone: the activity is back, showing the running feed or the count; only one activity. If it doesn't come back, a warning shows instead of the checkmark with a line saying why: note that text |
| D5i | Long-press the island during a feed and after D5, before and after the count passes an hour | Expanded: "Since last feed", the full clock ("1:00:00", not "1:00:…") and the line about the last feed all show without "…", with the "+" on the right; during a feed, the total and "Feeding" over the side pills. Compact: the full clock, not cut off |
| D5j | With a baby photo and name set, end a feed, then log a bottle; check with the phone in light mode and dark mode, before and after an hour | Lock Screen (always black): the photo with a tiny bee, the name under it, "N min, N sec ago" ticking (then "1 hr, N min ago"), "Last fed: <time>", the breastfeeding icon and "L 12m · R 9m" (bottle and amount after the bottle), and an indigo "+" that opens Home. Nothing cut off. Remove the photo, Refresh Live Activity: the initial in a rose circle |
| D6 | Double-tap End | One completed session, no errors |
| D7 | Background app, open 3 other apps, return | Timer accurate |
| D8 | Force-quit during active feed | Record what iOS does with the activity; reopening restores the session; activity reconciled |
| D9 | Restart iPhone during active feed | Record whether the activity survives; on open, session restored and activity re-requested; durations correct |
| D10 | Feed across midnight | Calendar dot on start day; durations correct |
| D11 | Change time zone mid-feed | Durations unchanged; history times sensible |
| D12 | Manually set clock +1 h mid-feed (same boot) | Recovery detects it and offers a correction |
| D12b | Set clock −2 h mid-feed after a side switch, force-quit, relaunch | Still detected as a clock change (boot ID unchanged); "Fix start time" keeps both segments' lengths |
| D13 | Leave a feed running 8 h+ | Activity ends by system; "still feeding?" notification fired earlier; on open, recovery sheet + activity re-requested |
| D14 | Disable Live Activities in iOS Settings, start feed | App works; gentle hint shown; no crash |
| D15 | Compact / minimal island with another app's activity (e.g. a timer) | Minimal presentation renders correctly |
| D16 | Dark mode, large Dynamic Type, VoiceOver on Lock Screen activity | Readable; buttons labeled |
| D17 | Low Power Mode | Timer still accurate (rendered by system) |
| D18 | Reminder fires after configured interval; suppressed in quiet hours | As configured |
| D19 | With the phone locked (not just asleep), tap Switch, Pause, Resume and End on the Lock Screen activity, without Face ID looking at you (cover the camera) | Each tap takes effect with no unlock prompt; on unlock the app agrees. Before the first unlock after a restart the buttons can't work, because the store is still encrypted |
| D20 | Two iPhones on the same Apple ID: log a feed on one | It appears on the other within a minute with the app open (Settings → iCloud shows "Up to date") |
| D21 | Settings → Sharing → Share with your partner, send the invitation in Messages | Row shows "Partner · Invited"; the message shows the baby's name ("Ella's feeding log") |
| D22 | Partner taps the invitation on their iPhone (Newbee installed, own Apple ID) | Newbee opens, "You're sharing feeds" appears; both phones show both parents' earlier feeds, with no duplicates |
| D23 | Each parent logs a feed, edits one of the other's and deletes one | Both phones agree after each step |
| D24 | Both phones in airplane mode: edit the same feed on both, then go back online | The later edit wins on both phones; nothing is duplicated |
| D25 | Owner taps Partner → Stop Sharing (or the partner leaves) | Partner sees "Sharing has ended" and keeps every feed so far; new feeds no longer cross |
| D26 | Start a feed on one phone while sharing and leave it running past the "Still feeding?" time | The other phone's app shows the running timer once opened (its Lock Screen activity appears only then). "Still feeding?" arrives only on the phone that started the feed |
| D27 | On-Call Shift: tap "Start on-call" on one phone and pick an end time | Both phones show who is on call within a minute; the feeding reminder arrives only on the on-call phone, even in quiet hours |
| D28 | Ring as alarm on (iOS 26), phone on Silent | The reminder rings as an alarm with a Stop button |
| D29 | Tap Take over on the other phone, then End | Both phones follow each change; after End both are back to normal reminders |
| D30 | Let a shift run to its end time | The parent who slept gets "While you slept" and sees the card on Home until they close it; the parent on call sees neither |
| D31 | Look at Home, History (filter and + menus), a Day in Calendar, the edit sheet and the Lock Screen after a feed, in light and dark mode | Breastfeed, Bottle and Pumping show the new two-tone icons (parent with baby, bottle, pump), crisp and in each feed's color; menus show them too |
| D32 | Settings → Appearance → Live Activity: pick Dark Sage, then Light Ocean, then Black, then Match app theme, with the since-last-feed activity and then a running feed on the Lock Screen | The Lock Screen card changes to each color within a few seconds (text readable, "+" in the card's color); the expanded Dynamic Island stays black with its "+" in the picked color; changing the app Color while a card is picked leaves the card as picked |
| D33 | iPhone on iOS 26+, connected to CarPlay (a car or Xcode's CarPlay Simulator): start a feed, switch side, pause, then End | The CarPlay Dashboard shows the black Newbee card: the running side's L/R badge, the total ticking and "Feeding on left"; "Paused" with a ring badge when paused; after End the baby photo with the bee, "28 min, 30 sec ago" and "Last fed: <time>". Nothing on it reacts to a tap. An Apple Watch's Smart Stack shows the same card |
| D34 | Add the Newbee widget to the Home Screen (small; there is no medium size). Check it with no feed running, then start a feed in the app and go Home, then pause and end it. Tap the widget during a feed and after. Then change Color and Appearance in Settings | After a feed: photo with the bee, the feed icon, "x min, y sec ago", "Last fed <time>", side times or bottle amount. During a feed: side badge, "Feeding on left" / "Paused", the total ticking, "Started <time>". Each change shows by the time you're back on the Home Screen. A tap opens the timer during a feed, else Home. The widget follows the new color and light/dark within a few seconds |
| D35 | While sharing, start a feed and open Newbee on both phones so both show it on the Lock Screen. Lock both, then tap End on one phone's Lock Screen or Dynamic Island without opening Newbee. Try once from each parent's phone | Within a minute the other phone's Live Activity switches to the since-last-feed count, and the feed is in its History when opened. Neither phone needs Newbee opened for it |
| D36 | Settings → Notifications: turn on Wake-up reminder, 30 min. Log a feed, then tap Start on Home's Sleep row and lock the phone. Look at the Lock Screen and the Dynamic Island, wait for the reminder, then tap Woke up on the Lock Screen (unlock when asked) | The sleep card shows "Asleep", the time ticking and "Reminder at <time>", above the since-last-feed card; the Dynamic Island shows the moon and the sleep time. At 30 min a "Time to wake up" notification arrives, even in quiet hours, and the card says the same. Woke up removes the card and the notification, and the nap is in Recent and History |
| D37 | While sharing (after the CloudKit schema with `Sleep` is deployed), start the sleep timer on one phone and open Newbee on the other, then tap Woke up on the second phone | The timer shows on both with the same start; after Woke up both show the nap in History and neither keeps a sleep card |

## 6. CI

`.github/workflows/ci.yml`:
1. **Package tests (Linux)**: `swift test` in `Packages/NewbeeKit` and `Packages/NewbeeShared`. About 1.5 min.
2. **iOS build and unit tests (latest iOS)** and **(iOS 18 minimum)**: build and run `NewbeeTests`.
3. **iOS UI tests (latest iOS)**: builds and runs `NewbeeUITests` on its own Mac, alongside the unit-test jobs, so the slow UI tests don't wait for the unit tests. One simulator only: 3 parallel clones overloaded the runner and tests timed out.

All iOS jobs boot the simulator and wait for it to finish before building; a freshly booted simulator made early UI tests fail with "Timed out while acquiring background assertion", and booting during the build slowed the build down too much. Code coverage is off in CI to save build time.

macOS runner minutes cost 10× Linux on private repos. Keep the iOS job to PRs plus `main`.

## 7. Definition of done (per feature)

Unit and integration tests written and green in CI. Builds without warnings. Previews for all states. Accessibility labels. Checklist row updated. Device rows (if any) passed on Robby's iPhone. **No feature is called complete without its behavior being tested** (guide rule 17).
