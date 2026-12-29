import XCTest

/// Screenshots of new screens, taken to review them before a pull request: Actions → Screenshots →
/// Run workflow → "ReviewScreenshots". Not App Store material.
final class ReviewScreenshots: ScreenshotTestCase {
    /// Settings → Sharing in each state, and what "Delete all data" says while sharing.
    @MainActor
    func testSharing() throws {
        for state in ["notShared", "invited", "shared", "joined"] {
            let app = launch(["-sharingPreview", state])
            app.tabBars.buttons["Settings"].tap()
            let row = app.buttons["settings.sharing"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            reveal(row, in: app)
            settle()
            capture("sharing-\(state)")

            if state == "shared" || state == "joined" {
                // Delete all is on the Your data page.
                app.openYourData()
                let deleteAll = app.buttons["settings.deleteAll"].firstMatch
                reveal(deleteAll, in: app)
                deleteAll.tap()
                XCTAssertTrue(app.textFields["deleteAll.confirmField"].waitForExistence(timeout: 5))
                settle()
                capture("sharing-\(state)-delete-all")
            }
            app.terminate()
        }
    }

    /// The Night Shift card on Home in each state, and its section in Settings.
    @MainActor
    func testNightShift() throws {
        let controls = [
            "offerStart": "nightShift.start", "onDuty": "nightShift.end",
            "partnerOnDuty": "nightShift.takeOver", "summary": "nightShift.dismiss",
        ]
        for state in ["offerStart", "onDuty", "partnerOnDuty", "summary"] {
            let app = launch(["-sharingPreview", "shared", "-nightShiftPreview", state])
            let control = app.buttons[controls[state]!].firstMatch
            XCTAssertTrue(control.waitForExistence(timeout: 15))
            reveal(control, in: app)
            settle()
            capture("night-shift-\(state)")

            if state == "offerStart" {
                // Tapping Start asks for the end time.
                control.tap()
                let confirm = app.buttons["nightShift.confirmStart"].firstMatch
                XCTAssertTrue(confirm.waitForExistence(timeout: 10))
                settle()
                capture("night-shift-pick-end")
            }

            if state == "onDuty" {
                app.tabBars.buttons["Settings"].tap()
                XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
                // Bring the whole On-Call Shift section, footer included, above the tab bar.
                let alarm = app.descendants(matching: .any)["settings.nightShiftAlarm"].firstMatch
                reveal(alarm, in: app)
                settle()
                capture("night-shift-settings")
            }
            app.terminate()
        }
    }

    /// The since-last-feed Live Activity (always dark), drawn in the app on mock Lock Screen and
    /// Dynamic Island shapes (`LiveActivityReviewGallery`).
    @MainActor
    func testSinceLastFeedLiveActivity() throws {
        for page in ["lockScreen", "lockScreenPink", "lockScreenThemes", "lightCards", "darkCards", "island"] {
            let app = launch(["-liveActivityReview", page])
            let plus = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", "Open Newbee to start a feed")).firstMatch
            XCTAssertTrue(plus.waitForExistence(timeout: 15))
            settle()
            capture("since-last-feed-\(page)")
            app.terminate()
        }
    }

    /// The Live Activity's small layout for CarPlay and Apple Watch, drawn in the app on mock
    /// Dashboard and Smart Stack tiles (`LiveActivityReviewGallery`).
    @MainActor
    func testCarPlayLiveActivity() throws {
        let app = launch(["-liveActivityReview", "carPlay"])
        let page = app.descendants(matching: .any)["liveActivityReview.carPlay"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 15))
        settle()
        capture("carplay-live-activity")
        app.terminate()
    }

    /// The Home Screen widget, small and medium, drawn in the app on a mock Home Screen
    /// (`LiveActivityReviewGallery`): every state in light, then dark, then other color themes.
    @MainActor
    func testHomeScreenWidget() throws {
        for page in ["homeWidgetLight", "homeWidgetDark", "homeWidgetThemes"] {
            let app = launch(["-liveActivityReview", page])
            let widgets = app.descendants(matching: .any)["liveActivityReview.homeWidget"].firstMatch
            XCTAssertTrue(widgets.waitForExistence(timeout: 15))
            settle()
            capture("home-widget-\(page.dropFirst("homeWidget".count).lowercased())")
            app.terminate()
        }
    }

    /// The sleep timer: its row on Home awake and asleep, the edit sheet, History, the wake-up
    /// reminder in Settings, and the Live Activity (`LiveActivityReviewGallery`).
    @MainActor
    func testSleepTimer() throws {
        var app = launch(["-sleepReview", "awake"])
        XCTAssertTrue(app.buttons["sleep.start"].firstMatch.waitForExistence(timeout: 15))
        settle()
        capture("sleep-home-awake")
        app.terminate()

        app = launch(["-sleepReview", "asleep"])
        let timer = app.buttons["sleep.timer"].firstMatch
        XCTAssertTrue(timer.waitForExistence(timeout: 15))
        settle()
        capture("sleep-home-asleep")
        timer.tap()
        XCTAssertTrue(app.switches["sleep.stillAsleep"].firstMatch.waitForExistence(timeout: 5))
        settle()
        capture("sleep-edit")
        app.buttons["Cancel"].firstMatch.tap()
        let wake = app.buttons["sleep.wake"].firstMatch
        XCTAssertTrue(wake.waitForExistence(timeout: 5))
        wake.tap()
        XCTAssertTrue(app.buttons["sleep.undo"].firstMatch.waitForExistence(timeout: 5))
        settle()
        capture("sleep-home-woke-up")
        app.tabBars.buttons["History"].tap()
        settle()
        capture("sleep-history")
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        app.openSettingsPage("settings.notificationsPage", title: "Notifications")
        XCTAssertTrue(app.switches["settings.wakeUpToggle"].firstMatch.waitForExistence(timeout: 5))
        settle()
        capture("sleep-settings")
        app.terminate()

        app = launch(["-liveActivityReview", "sleep"])
        XCTAssertTrue(app.buttons["Woke up"].firstMatch.waitForExistence(timeout: 15))
        settle()
        capture("sleep-live-activity")
        app.terminate()
    }

    /// Discard top left on the timer and on the Feed saved summary, and its confirmation.
    @MainActor
    func testDiscardButtons() throws {
        let app = launch()
        let breastfeed = app.buttons["breastfeedButton"].firstMatch
        XCTAssertTrue(breastfeed.waitForExistence(timeout: 15))
        breastfeed.tap()
        let startLeft = app.buttons["sideButton.left"].firstMatch
        XCTAssertTrue(startLeft.waitForExistence(timeout: 10))
        startLeft.tap()
        settle()
        capture("discard-timer")
        app.buttons["timer.discard"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Discard feed"].firstMatch.waitForExistence(timeout: 5))
        settle()
        capture("discard-timer-confirm")
        // On iPhone the dialog can show as a popover with no Cancel button: a tap outside
        // dismisses it.
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.exists {
            cancel.tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)).tap()
        }
        let confirm = app.buttons["Discard feed"].firstMatch
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        let end = app.buttons["End feed"].firstMatch
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        end.tap()
        XCTAssertTrue(app.buttons["summary.discard"].firstMatch.waitForExistence(timeout: 5))
        settle()
        capture("discard-summary")
        app.terminate()
    }

    /// The pink theme: Settings → Appearance with the theme and icon pickers, then each tab in
    /// pink. The simulator's appearance (light or dark) comes from the workflow input.
    @MainActor
    func testPinkTheme() throws {
        let app = launch(["-uiTestColorTheme", "pink"])
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 15))
        settle()
        capture("pink-home")
        app.tabBars.buttons["History"].tap()
        settle()
        capture("pink-history")
        app.tabBars.buttons["Insights"].tap()
        settle()
        capture("pink-insights")
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        app.openSettingsPage("settings.appearancePage", title: "Appearance")
        // A Form row can expose its buttons as any element type.
        let swatch = app.descendants(matching: .any)["settings.theme.standard"].firstMatch
        for _ in 0..<15 where !(swatch.exists && swatch.isHittable) {
            app.swipeUp()
        }
        settle()
        capture("pink-settings-appearance")
        // Back to indigo from the picker, to check the switch redraws everything.
        guard swatch.isHittable else {
            XCTFail("The Indigo swatch isn't on screen")
            return
        }
        swatch.tap()
        settle()
        capture("pink-settings-switched-to-indigo")
        app.terminate()
    }

    /// Settings → Appearance → Live Activity: the row, the page on "Match app theme" in the pink
    /// theme, then with a light and a dark card picked.
    @MainActor
    func testLiveActivityColors() throws {
        let app = launch(["-uiTestColorTheme", "pink"])
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        app.openSettingsPage("settings.appearancePage", title: "Appearance")
        let row = app.buttons["settings.liveActivityColor"].firstMatch
        reveal(row, in: app)
        settle()
        capture("live-activity-color-row")
        row.tap()
        XCTAssertTrue(app.navigationBars["Live Activity"].waitForExistence(timeout: 5))
        settle()
        capture("live-activity-color-match")
        for color in ["light.ocean", "dark.lavender", "dark.standard", "black"] {
            let choice = app.descendants(matching: .any)["settings.liveActivityColor.\(color)"].firstMatch
            reveal(choice, in: app)
            choice.tap()
            settle()
            capture("live-activity-color-\(color)")
        }
        app.navigationBars.buttons.firstMatch.tap()
        reveal(row, in: app)
        settle()
        capture("live-activity-color-row-picked")
        app.terminate()
    }

    /// Home and Insights in each of the other color themes.
    @MainActor
    func testOtherColorThemes() throws {
        for theme in ["sage", "ocean", "lavender", "peach"] {
            let app = launch(["-uiTestColorTheme", theme])
            XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 15))
            settle()
            capture("theme-\(theme)-home")
            app.tabBars.buttons["Insights"].tap()
            settle()
            capture("theme-\(theme)-insights")
            app.terminate()
        }
    }

    /// Settings with help text behind (i) buttons in the section headers, and two of the popovers.
    @MainActor
    func testSettingsInfoButtons() throws {
        let app = launch(["-sharingPreview", "shared"])
        app.tabBars.buttons["Settings"].tap()
        let sharingInfo = app.buttons["settings.info.sharing"].firstMatch
        XCTAssertTrue(sharingInfo.waitForExistence(timeout: 10))
        settle()
        capture("settings-info-top")

        sharingInfo.tap()
        XCTAssertTrue(app.staticTexts["settings.infoText"].firstMatch.waitForExistence(timeout: 5))
        settle()
        capture("settings-info-sharing-popover")
        // A tap outside the popover (on the title) closes it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        settle()

        app.openSettingsPage("settings.notificationsPage", title: "Notifications")
        let notificationsInfo = app.buttons["settings.info.notifications"].firstMatch
        XCTAssertTrue(notificationsInfo.waitForExistence(timeout: 5))
        settle()
        capture("settings-info-middle")
        notificationsInfo.tap()
        XCTAssertTrue(app.staticTexts["settings.infoText"].firstMatch.waitForExistence(timeout: 5))
        settle()
        capture("settings-info-notifications-popover")
        // Tap the empty space below the section and its popover to close it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap()
        settle()
        app.navigationBars["Notifications"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))

        // Your data and About open as their own pages.
        let bottomRows = app.buttons["settings.about"].firstMatch
        reveal(bottomRows, in: app)
        app.swipeUp()
        settle()
        capture("settings-info-bottom")
        app.openYourData()
        settle()
        capture("settings-your-data")
        // The first header on a page: its popover opens below, with all its text.
        app.buttons["settings.info.data"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["settings.infoText"].firstMatch.waitForExistence(timeout: 5))
        settle()
        capture("settings-info-your-data-popover")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.6)).tap()
        settle()
        app.navigationBars.buttons.firstMatch.tap()
        let about = app.buttons["settings.about"].firstMatch
        XCTAssertTrue(about.waitForExistence(timeout: 5))
        about.tap()
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 5))
        settle()
        capture("settings-about")
        app.terminate()
    }

    /// Settings → Breastfeeding: "Suggested starting side" with its "Switch from" choice, the
    /// picker's options, and the section once a fixed side hides "Switch from".
    @MainActor
    func testStartingSideSetting() throws {
        let app = launch()
        app.tabBars.buttons["Settings"].tap()
        let picker = app.descendants(matching: .any)["settings.startingSide"].firstMatch
        let switchFrom = app.descendants(matching: .any)["settings.switchFrom"].firstMatch
        // Settings is a lazy Form and the Breastfeeding section now starts below the fold (the
        // "Log pumping as total only" row above it), so its rows only exist once scrolled to.
        XCTAssertTrue(app.descendants(matching: .any)["settings.babyName"].firstMatch.waitForExistence(timeout: 10))
        reveal(picker, in: app)
        reveal(switchFrom, in: app)
        settle()
        capture("starting-side-alternate")

        switchFrom.tap()
        XCTAssertTrue(app.buttons["Side you started on"].firstMatch.waitForExistence(timeout: 5))
        settle()
        capture("starting-side-switch-from-menu")
        app.buttons["Side you started on"].firstMatch.tap()
        settle()

        // Room above the header so the popover isn't cut off by the navigation bar.
        app.swipeDown()
        settle()
        app.buttons["settings.info.breastfeeding"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["settings.infoText"].firstMatch.waitForExistence(timeout: 5))
        settle()
        capture("starting-side-info")
        // A tap in the left margin, well below the popover, closes it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.75)).tap()
        settle()
        reveal(picker, in: app)

        picker.tap()
        XCTAssertTrue(app.buttons["Always right"].firstMatch.waitForExistence(timeout: 5))
        settle()
        capture("starting-side-menu")
        app.buttons["Always right"].firstMatch.tap()
        settle()
        capture("starting-side-always-right")

        // Home says "Next: Right" and the timer tags Right as Suggested.
        app.tabBars.buttons["Home"].tap()
        let breastfeed = app.buttons["breastfeedButton"].firstMatch
        XCTAssertTrue(breastfeed.waitForExistence(timeout: 10))
        settle()
        capture("starting-side-home")
        breastfeed.tap()
        XCTAssertTrue(app.buttons["sideButton.right"].firstMatch.waitForExistence(timeout: 10))
        settle()
        capture("starting-side-timer")
        app.terminate()
    }

    /// Settings → Bottle and pumping with "Log pumping as total only" on, the Log Pumping sheet
    /// asking for one total, and History with the new total next to older left/right sessions.
    @MainActor
    func testPumpingTotalOnly() throws {
        let app = launch()
        app.tabBars.buttons["Settings"].tap()
        let toggle = app.switches["settings.pumpTotalOnly"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        reveal(toggle, in: app)
        settle()
        capture("pump-total-settings-off")
        // The switch itself sits at the trailing edge of the row.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        settle()
        let presets = app.descendants(matching: .any)["settings.pumpTotalPresets"].firstMatch
        XCTAssertTrue(presets.waitForExistence(timeout: 5))
        presets.tap()
        settle()
        capture("pump-total-settings-on")

        app.tabBars.buttons["Home"].tap()
        let logPump = app.buttons["logPumpButton"].firstMatch
        XCTAssertTrue(logPump.waitForExistence(timeout: 10))
        logPump.tap()
        XCTAssertTrue(app.buttons["pump.more.total"].firstMatch.waitForExistence(timeout: 5))
        settle()
        capture("pump-total-sheet")
        app.buttons["pump.save"].firstMatch.tap()
        settle()

        app.tabBars.buttons["History"].tap()
        settle()
        capture("pump-total-history")
        app.terminate()
    }

    /// Insights on each range: the feeds chart's date labels, then the Bottles and Pumping cards.
    @MainActor
    func testInsightsPumping() throws {
        let app = launch()
        app.tabBars.buttons["Insights"].tap()
        let feedsCard = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Feeds '")).firstMatch
        XCTAssertTrue(feedsCard.waitForExistence(timeout: 10))
        for (range, name) in [("24 h", "24h"), ("7 d", "7d"), ("14 d", "14d"), ("30 d", "30d")] {
            app.buttons[range].firstMatch.tap()
            settle()
            capture("insights-\(name)-feeds")
            let pumping = app.staticTexts["Pumping"].firstMatch
            for _ in 0..<8 where !(pumping.exists && pumping.isHittable && pumping.frame.minY < app.frame.height * 0.45) {
                app.swipeUp(velocity: .slow)
            }
            settle()
            capture("insights-\(name)-pumping")
            // Back to the top for the next range.
            for _ in 0..<8 where !feedsCard.isHittable {
                app.swipeDown(velocity: .fast)
            }
        }
        app.terminate()
    }

    /// Insights → "When feeds happen" (hourly bars with the busiest stretch) on each multi-day range.
    @MainActor
    func testInsightsFeedTimes() throws {
        let app = launch()
        app.tabBars.buttons["Insights"].tap()
        let feedsCard = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Feeds '")).firstMatch
        XCTAssertTrue(feedsCard.waitForExistence(timeout: 10))
        for (range, name) in [("7 d", "7d"), ("14 d", "14d"), ("30 d", "30d")] {
            app.buttons[range].firstMatch.tap()
            settle()
            let card = app.staticTexts["When feeds happen"].firstMatch
            for _ in 0..<10 where !(card.exists && card.isHittable && card.frame.minY < app.frame.height * 0.4) {
                app.swipeUp(velocity: .slow)
            }
            settle()
            capture("insights-\(name)-feed-times")
            // Back to the top for the next range.
            for _ in 0..<10 where !feedsCard.isHittable {
                app.swipeDown(velocity: .fast)
            }
        }
        app.terminate()
    }

    /// Insights on 7 d: each card's restyled chart (Time between feeds curve, Breastfeeding ring,
    /// Bottles bars), one capture per card scrolled near the top.
    @MainActor
    func testInsightsInteractiveCharts() throws {
        let app = launch()
        app.tabBars.buttons["Insights"].tap()
        let feedsCard = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Feeds '")).firstMatch
        XCTAssertTrue(feedsCard.waitForExistence(timeout: 10))
        app.buttons["7 d"].firstMatch.tap()
        settle()
        capture("insights-7d-feeds-card")
        for (title, name) in [("Time between feeds", "intervals"), ("Breastfeeding", "breast"), ("Bottles", "bottles")] {
            // Short drags, so the card stops near the top instead of scrolling past it.
            let card = app.staticTexts[title].firstMatch
            for _ in 0..<20 where !(card.exists && card.frame.minY < app.frame.height * 0.3) {
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
            }
            settle()
            capture("insights-7d-\(name)-card")
        }
        app.terminate()
    }

    /// History → Calendar → Day: the hour grid for today and yesterday, then Week and Month, and a
    /// tap on a day in each opening it in Day.
    @MainActor
    func testDayCalendar() throws {
        let app = launch()
        app.tabBars.buttons["History"].tap()
        let calendarMode = app.segmentedControls.buttons["Calendar"].firstMatch
        XCTAssertTrue(calendarMode.waitForExistence(timeout: 10))
        calendarMode.tap()
        let dayScope = app.segmentedControls.buttons["Day"].firstMatch
        XCTAssertTrue(dayScope.waitForExistence(timeout: 5))
        dayScope.tap()
        settle()
        capture("day-today")
        app.buttons["Previous day"].firstMatch.tap()
        settle()
        capture("day-yesterday")
        app.swipeDown()
        settle()
        capture("day-yesterday-earlier")

        // Back to Week: yesterday's week, yesterday highlighted, the week's totals underneath.
        app.segmentedControls.buttons["Week"].firstMatch.tap()
        settle()
        capture("week-range-header")
        // Today's day header, in the current week (yesterday may be in the week before).
        app.navigationBars.buttons["Today"].firstMatch.tap()
        let today = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", ", today")).firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        today.tap()
        settle()
        XCTAssertTrue(dayScope.isSelected, "Tapping a day in Week didn't open Day")
        capture("week-tap-opens-day")

        app.segmentedControls.buttons["Month"].firstMatch.tap()
        settle()
        capture("month-overview")
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        today.tap()
        settle()
        XCTAssertTrue(dayScope.isSelected, "Tapping a day in Month didn't open Day")
        app.terminate()
    }

    /// History without its title, the Day totals on one row, and the Save pill on the edit sheets.
    @MainActor
    func testHistoryPolish() throws {
        let app = launch()
        app.tabBars.buttons["History"].tap()
        let calendarMode = app.segmentedControls.buttons["Calendar"].firstMatch
        XCTAssertTrue(calendarMode.waitForExistence(timeout: 10))
        settle()
        capture("polish-history-list")

        calendarMode.tap()
        let dayScope = app.segmentedControls.buttons["Day"].firstMatch
        XCTAssertTrue(dayScope.waitForExistence(timeout: 5))
        dayScope.tap()
        app.buttons["Previous day"].firstMatch.tap()
        settle()
        capture("polish-day-totals")

        app.tabBars.buttons["Home"].tap()
        let bottle = app.buttons["logBottleButton"].firstMatch
        if bottle.waitForExistence(timeout: 5) {
            bottle.tap()
            XCTAssertTrue(app.buttons["bottle.save"].firstMatch.waitForExistence(timeout: 5))
            settle()
            capture("polish-bottle-sheet")
            app.buttons["Cancel"].firstMatch.tap()
        }
        let pump = app.buttons["logPumpButton"].firstMatch
        if pump.waitForExistence(timeout: 5) {
            pump.tap()
            XCTAssertTrue(app.buttons["pump.save"].firstMatch.waitForExistence(timeout: 5))
            settle()
            capture("polish-pump-sheet")
            app.buttons["Cancel"].firstMatch.tap()
        }
        app.terminate()
    }

    /// Duration on Bottle, Pumping and the past-breastfeed sheet: the wheel that opens on a tap,
    /// typing minutes on the number pad, and the value afterwards.
    @MainActor
    func testDurationEntry() throws {
        let app = launch()
        let bottle = app.buttons["logBottleButton"].firstMatch
        XCTAssertTrue(bottle.waitForExistence(timeout: 10))
        bottle.tap()
        let toggle = app.switches["bottle.hasDuration"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        reveal(toggle, in: app)
        if (toggle.value as? String) != "1" {
            // The switch itself sits at the trailing edge of the row.
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        }
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 5))
        toggle.swipeUp()
        settle()
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "25 min")
        settle()
        capture("duration-bottle-wheel")

        let bottleMinutes = app.textFields["bottle.duration.minutes"].firstMatch
        XCTAssertTrue(bottleMinutes.waitForExistence(timeout: 5))
        bottleMinutes.tap()
        bottleMinutes.typeText("45")
        settle()
        capture("duration-bottle-typing")
        app.buttons["keyboard.done"].firstMatch.tap()
        settle()
        capture("duration-bottle-typed")
        app.buttons["Cancel"].firstMatch.tap()

        let pump = app.buttons["logPumpButton"].firstMatch
        XCTAssertTrue(pump.waitForExistence(timeout: 5))
        pump.tap()
        let pumpRow = app.buttons["pump.duration"].firstMatch
        XCTAssertTrue(pumpRow.waitForExistence(timeout: 5))
        reveal(pumpRow, in: app)
        pumpRow.tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 5))
        // Swipe on the switch row, not the duration row: a swipe there can land as a tap and
        // close the wheel again.
        app.switches["pump.hasDuration"].firstMatch.swipeUp()
        settle()
        capture("duration-pump-wheel")
        app.buttons["Cancel"].firstMatch.tap()

        let breastfeed = app.buttons["breastfeedButton"].firstMatch
        XCTAssertTrue(breastfeed.waitForExistence(timeout: 5))
        breastfeed.tap()
        let addPast = app.buttons["timer.addPastFeed"].firstMatch
        XCTAssertTrue(addPast.waitForExistence(timeout: 5))
        addPast.tap()
        let left = app.buttons["breastEdit.duration.left"].firstMatch
        XCTAssertTrue(left.waitForExistence(timeout: 5))
        left.tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 5))
        settle()
        capture("duration-breast-wheel")
        let rightMinutes = app.textFields["breastEdit.duration.right.minutes"].firstMatch
        XCTAssertTrue(rightMinutes.waitForExistence(timeout: 5))
        rightMinutes.tap()
        rightMinutes.typeText("12")
        settle()
        capture("duration-breast-typing")
        app.terminate()
    }

    /// Home's Recent list with five entries, a pumping session among them, and the pumping edit
    /// sheet that a tap on it opens.
    @MainActor
    func testHomeRecent() throws {
        let app = launch()
        // Log a pumping session now, so one is in the latest five whatever time the run starts.
        let pump = app.buttons["logPumpButton"].firstMatch
        XCTAssertTrue(pump.waitForExistence(timeout: 10))
        pump.tap()
        let save = app.buttons["pump.save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        let leftPreset = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "pump.preset.left.")).firstMatch
        if leftPreset.waitForExistence(timeout: 3) { leftPreset.tap() }
        let rightPreset = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "pump.preset.right.")).firstMatch
        if rightPreset.exists { rightPreset.tap() }
        save.tap()
        XCTAssertTrue(pump.waitForExistence(timeout: 10))

        let rows = app.buttons.matching(identifier: "home.recent.row")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
        reveal(rows.element(boundBy: rows.count - 1), in: app)
        settle()
        XCTAssertEqual(rows.count, 5)
        capture("home-recent")

        let pumpRow = rows.matching(NSPredicate(format: "label CONTAINS %@", "Pumping")).firstMatch
        XCTAssertTrue(pumpRow.exists)
        pumpRow.tap()
        XCTAssertTrue(app.buttons["pump.save"].firstMatch.waitForExistence(timeout: 5))
        settle()
        capture("home-recent-pump-edit")
        app.terminate()
    }

    /// Scrolls the list until `element` can be tapped.
    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 where !element.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }
}
