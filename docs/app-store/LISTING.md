# App Store listing (v1.0)

Draft copy for App Store Connect → Newbee → App Information and the 1.0 version page.
American English. Character limits are Apple's; counts are noted where they are tight.

## App Information

| Field | Value | Limit |
|---|---|---|
| Name | Newbee: Nursing Timer & Log | 27 / 30 |
| Subtitle | Feeds from your Lock Screen | 27 / 30 |
| Primary category | Health & Fitness | |
| Secondary category | Lifestyle | |
| Content rights | Does not contain, show, or access third-party content | |
| Age rating | 4+ (every content question answered "None") | |
| Price | Free, no in-app purchases | |
| Availability | All countries and regions, English (U.S.) listing | |

The name and subtitle lead with what sets Newbee apart (the Lock Screen timer) instead of the
generic category words. They were changed after Apple's 4.3(a) rejection on 2026-11-13; the first
submission used "Newbee: Baby Feeding Tracker" and "Breastfeeding timer & bottles". The name on
the Home Screen stays "Newbee" either way (`CFBundleDisplayName`).

## Version 1.0

### Promotional text (170)

> The feeding timer that lives on your Lock Screen. Share the log with your partner, and let On-Call Shift keep one phone quiet while the other parent is on call.

158 / 170.

### Description (4,000)

> Newbee puts your baby's feeds on your Lock Screen. Start a breastfeed with one tap, then switch sides, pause and end it from the Lock Screen or Dynamic Island at 3 a.m., without opening an app. Between feeds it keeps counting the time since your baby last ate, right where you can see it.
>
> No account. No ads. No subscription. Nothing you enter is collected by us.
>
> ON YOUR LOCK SCREEN AND DYNAMIC ISLAND
> • Switch sides, pause and end a feed without opening the app
> • A "since last feed" clock between feeds
> • A small Home Screen widget with the time since the last feed, or the running timer
> • On CarPlay (iOS 26 and later), the feed timer and the time since the last feed show on the Dashboard while you drive
> • Time stays exact if the app closes, your iPhone restarts, or you change time zones
> • Fell asleep with the timer running? Newbee asks and helps you fix the entry
>
> ON-CALL SHIFT, FOR TWO TIRED PARENTS
> • Share the feeding log with your partner through iCloud. You both see and log the same feeds
> • Tap "Start on-call" and pick when your shift ends
> • Feeding reminders ring only on the on-call parent's iPhone, so the other parent can sleep
> • When the shift ends, the parent who slept sees "While you slept": how many feeds, and when
>
> EVERY KIND OF FEED
> • Breastfeeding by side, with a suggestion for which side to start on next
> • Bottle feeds: breast milk, formula, or other, in oz or mL, with quick presets
> • Pumping sessions with left and right amounts
> • Add or edit past feeds anytime, with notes
> • Undo for accidental taps
>
> SEE THE PATTERNS
> • Home shows the last feed, last side, and today at a glance
> • History with filters and a calendar view
> • Insights: how often, how long, and how much over 7, 14, or 30 days, plus the last 24 hours
> • A daily rhythm curve that shows when feeds usually happen. Press and hold any chart for the exact numbers
>
> MADE FOR 3 A.M.
> • Big, one-handed controls
> • Dark mode and Dynamic Type
> • Six color themes, each with a matching bee app icon
> • Gentle reminders since the last feed, with quiet hours
>
> A REPORT FOR YOUR PEDIATRICIAN
> • Export a clean PDF feeding report or a CSV file
>
> BRING YOUR HISTORY, KEEP IT IN SYNC
> • Switching trackers? Import your feeds from a CSV export
> • Optional iCloud sync between your own iPhones. It's off until you turn it on
>
> PRIVATE BY DESIGN
> • No account, no ads, no tracking
> • Your data stays on your iPhone unless you turn on iCloud sync or sharing, and then it lives in your own iCloud. It is never collected by us
>
> Newbee is a log, not medical advice. Always talk to your pediatrician about feeding concerns.

Everything in this description is in TestFlight builds from main on or after 2026-12-14 (PR #105,
version 1.0.0). Don't submit an older build with this text: the Home Screen widget, CarPlay
Live Activity and rhythm curve are newer than build 61.

### Keywords (100)

```
baby,feeding,tracker,breastfeeding,bottle,newborn,pumping,formula,infant,lactation,feed,diary,milk
```
98 / 100. These now carry the category words that left the name and subtitle. Words in the name
and subtitle (nursing, timer, log, feeds, lock, screen) are indexed anyway. No competitor names
(Apple rejects them).

### What's New in This Version

> First release. Welcome to Newbee!

### URLs

| Field | Value |
|---|---|
| Support URL | https://robby-jones.github.io/Newbee/support.html |
| Marketing URL | https://robby-jones.github.io/Newbee/ (optional) |
| Privacy Policy URL | https://robby-jones.github.io/Newbee/privacy.html |

### Copyright

`2026 Robby Jones`

## App Review information

- **Sign-in required:** No (there is no account).
- **Contact:** Robby's name, phone and email (only Apple sees these).
- **Notes for the reviewer:** the full text Apple asked for under Guideline 2.1, and the shot
  list for the screen recording, are in [APP_REVIEW_NOTES.md](APP_REVIEW_NOTES.md).

## Screenshots

Ten captioned screenshots, 1206 x 2622, in this order. The first three show the Lock Screen and
Dynamic Island and come from a real iPhone (the Simulator can't show the Lock Screen). The rest come
from the **Screenshots** workflow, light and dark runs, and are framed with
`app-store/frame-screenshots.py` in the project files.

| # | Screen | Caption | Source |
|---|---|---|---|
| 1 | Lock Screen, timer running | Your feeding timer, on the Lock Screen | iPhone |
| 2 | Dynamic Island expanded | Switch sides without opening the app | iPhone |
| 3 | Lock Screen between feeds (current dark card) | Always know when your baby last ate | iPhone, new capture needed |
| 4 | Home with the On-Call Shift card | On-Call Shift: one parent on call, one asleep | workflow light `07-on-call` |
| 5 | Home | Breast, bottle and pumping in two taps | workflow light `01-home` |
| 6 | Insights | See the pattern in every feed | workflow light `05-insights` |
| 7 | PDF report | Every feed, ready for your pediatrician | real report, `make-pdf-report-screen.py` |
| 8 | On-Call Shift, dark | On-Call Shift: one parent on call, one asleep | workflow dark `07-on-call` |
| 9 | Timer, dark | Switch sides with one tap, even at 3 AM | workflow dark `02-timer` |
| 10 | Home Screen widget and CarPlay | On your Home Screen and in your car | widget and CarPlay renders, `make-widget-carplay-screen.py` |

Apple shows up to 10. The first three appear in search results, so they carry the main job.
Every screenshot must match the build you submit: re-capture after any change to those screens.

Upload them to the **iPhone with Dynamic Island (medium display)** tab. Apple scales them for
other iPhones. Skip the iPhone Duo, iPad and Apple Watch tabs: Newbee is iPhone-only.
