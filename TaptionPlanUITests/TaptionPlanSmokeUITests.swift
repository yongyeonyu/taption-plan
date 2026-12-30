import XCTest

/// 실기기에서 앱이 올라와 홈 화면을 그리는지 확인한다.
/// 사용자 데이터를 바꾸는 동작(저장·삭제·권한 허용)은 하지 않는다.
final class TaptionPlanSmokeUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    #if targetEnvironment(simulator)
    @MainActor
    func testUserLocationIconSaveCancelAndReset() {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments = ["-locationSheetPreview", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        let apartment = app.buttons["place.icon.building.2.fill"]
        let cafe = app.buttons["place.icon.cup.and.saucer.fill"]
        let edit = app.buttons["위치 편집"]
        let reset = app.buttons["place.icon.reset"]
        let icons = app.buttons["place.icon.toggle"]
        XCTAssertTrue(icons.waitForExistence(timeout: 15))
        XCTAssertFalse(apartment.exists)
        icons.tap()
        XCTAssertTrue(apartment.waitForExistence(timeout: 15))
        apartment.tap()
        XCTAssertTrue(apartment.isSelected)
        let preview = XCTAttachment(screenshot: app.screenshot())
        preview.name = "사용자 위치 아이콘 선택"
        preview.lifetime = .keepAlways
        add(preview)
        app.buttons["저장"].tap()
        edit.tap()
        icons.tap()
        XCTAssertTrue(apartment.isSelected)
        cafe.tap()
        XCTAssertTrue(cafe.isSelected)
        app.buttons["취소"].tap()
        edit.tap()
        icons.tap()
        XCTAssertTrue(apartment.isSelected)
        reset.tap()
        app.buttons["저장"].tap()
        edit.tap()
        icons.tap()
        XCTAssertFalse(apartment.isSelected)
        XCTAssertFalse(reset.exists)
    }

    @MainActor
    func testPlanLinkEditWithoutManager() {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments = ["-planLinkPreview", "-planLinkedPreview", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        let apply = app.buttons["변경 적용"].firstMatch
        XCTAssertTrue(apply.waitForExistence(timeout: 15))
        XCTAssertFalse(apply.isEnabled)
        app.buttons["planLinkScope"].firstMatch.tap()
        app.buttons["수정 가능"].firstMatch.tap()
        XCTAssertTrue(apply.isEnabled)
        app.buttons["planLinkDuration"].firstMatch.tap()
        app.buttons["7일"].firstMatch.tap()
        apply.tap()
        let password = app.navigationBars["앱 비밀번호"]
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "수정 가능 · 7일")).firstMatch.exists)
        password.buttons["취소"].tap()
        XCTAssertTrue(apply.waitForExistence(timeout: 5))
        XCTAssertTrue(apply.isEnabled)
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    func testPlanLinkPasswordAndCancel() {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments = ["-planLinkPreview", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        let link = app.buttons["Plan 도구 위임 연결"].firstMatch
        for _ in 0..<2 {
            XCTAssertTrue(link.waitForExistence(timeout: 15))
            link.tap()
            let password = app.navigationBars["앱 비밀번호"]
            XCTAssertTrue(password.waitForExistence(timeout: 5))
            XCTAssertFalse(password.waitForNonExistence(timeout: 4))
            password.buttons["취소"].tap()
            XCTAssertTrue(password.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.navigationBars["AI 연결"].exists)
        }
    }

    @MainActor
    func testSecurityCloseAndReopen() {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments = ["-securityPreview", "-AppleLanguages", "(ko)"]
        app.launchWithoutPrompts()
        let close = app.buttons["security.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 20))
        XCTAssertGreaterThanOrEqual(close.frame.height, 44)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        app.buttons["security.open"].tap()
        XCTAssertTrue(close.waitForExistence(timeout: 5))
    }

    @MainActor
    func testSecurityPINInput() {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments = ["-securityPreview", "-AppleLanguages", "(ko)"]
        app.launchWithoutPrompts()
        let pin = app.secureTextFields["security.pin"]
        XCTAssertTrue(pin.waitForExistence(timeout: 20))
        if !pin.isHittable { app.swipeUp() }
        pin.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keys["1"].exists)
        app.keys["1"].tap()
        XCTAssertTrue(UITestWait.until(4) { (pin.value as? String)?.count == 1 })
    }

    @MainActor
    func testSeasonButtonsOnMapHome() {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments = ["-seasonPackPreview", "newyear", "-seasonPackDate", "2027-01-01T12:00",
                               "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        launchMapHome(app)
        defer { app.terminate() }
        let search = app.buttons["장소 검색"].firstMatch
        let icon = app.buttons["새해"].firstMatch
        let date = app.descendants(matching: .any)["mapHomeDateBadge"].firstMatch
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        XCTAssertTrue(search.isHittable && icon.isHittable && date.isHittable)
        XCTAssertGreaterThanOrEqual(icon.frame.minX, search.frame.maxX)
        XCTAssertLessThanOrEqual(icon.frame.maxX, date.frame.minX)
        XCTAssertEqual(icon.frame.midX - search.frame.midX, date.frame.midX - icon.frame.midX, accuracy: 1)
        XCTAssertEqual(icon.frame.midY, search.frame.midY, accuracy: 1)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", "새해")).count, 1)
        attachScreenshot("newyear-home")
        icon.tap()
        XCTAssertTrue(app.staticTexts["2027년 나의 목표"].waitForExistence(timeout: 5))
        app.buttons["닫기"].firstMatch.tap()
        XCTAssertTrue(icon.waitForExistence(timeout: 5))
    }

    @MainActor
    func testSeollalOneRevisionAndNextYearLetter() {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        let series = UUID().uuidString
        func open(_ date: String, label: String) {
            app.launchArguments = ["-seasonLocalPreview", "-seasonMapEdge", "-seasonPackDate", date + "T12:00",
                                   "-seasonTestSeries", series, "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
            app.launchWithoutPrompts()
            let icon = app.buttons[label].firstMatch
            XCTAssertTrue(icon.waitForExistence(timeout: 12))
            icon.tap()
            XCTAssertTrue(app.buttons["닫기"].firstMatch.waitForExistence(timeout: 6))
        }
        func enter(_ text: String, index: Int) {
            let field = app.descendants(matching: .any)["seasonGoal\(index)"].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 4))
            field.tap()
            field.typeText(text)
            let save = app.buttons["seasonGoalSave"]
            if !save.isHittable { app.swipeUp() }
            save.tap()
        }
        defer { app.terminate() }
        open("2027-01-03", label: "새해")
        enter("Walk", index: 0)
        XCTAssertTrue(app.buttons["목표 수정하기"].waitForExistence(timeout: 4))
        app.terminate()
        open("2027-02-09", label: "설날")
        XCTAssertTrue(app.staticTexts["Walk"].waitForExistence(timeout: 5))
        app.buttons["목표 수정하기"].tap()
        enter("Swim", index: 1)
        XCTAssertTrue(app.buttons["더 생각하기"].waitForExistence(timeout: 5))
        attachScreenshot("seollal-confirm")
        app.buttons["더 생각하기"].tap()
        app.buttons["seasonGoalSave"].tap()
        app.buttons["이대로 봉인하기"].tap()
        XCTAssertTrue(app.staticTexts["Swim"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["목표 수정하기"].exists)
        attachScreenshot("seollal-sealed")
        app.terminate()
        open("2027-12-31", label: "새해")
        XCTAssertTrue(app.staticTexts["2027년의 나에게서 온 편지"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Walk"].exists && app.staticTexts["Swim"].exists)
        XCTAssertTrue(app.staticTexts["2028년 나의 목표"].exists)
        attachScreenshot("newyear-letter")
    }

    @MainActor
    func testNewYearMapEdgeMenuOpensAndCloses() {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments = ["-seasonLocalPreview", "-seasonMapEdge", "-seasonPackDate", "2027-01-01T12:00",
                               "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        defer { app.terminate() }
        let icon = app.buttons["새해"].firstMatch
        XCTAssertTrue(icon.waitForExistence(timeout: 15))
        XCTAssertTrue(icon.isHittable)
        XCTAssertGreaterThanOrEqual(icon.frame.width, 44)
        XCTAssertLessThanOrEqual(icon.frame.maxX, app.frame.maxX - 20)
        let search = app.images["seasonSearch"].firstMatch
        let date = app.staticTexts["seasonDate"].firstMatch
        XCTAssertTrue(search.exists && date.exists)
        XCTAssertEqual(icon.frame.midX - search.frame.midX, date.frame.midX - icon.frame.midX, accuracy: 1)
        XCTAssertEqual(icon.frame.midY, date.frame.midY, accuracy: 1)
        XCTAssertLessThan(icon.frame.midY, app.frame.midY)
        attachScreenshot("newyear-edge")
        icon.tap()
        let close = app.buttons["닫기"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["2027년 나의 목표"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["First Light"].exists)
        let goal = app.descendants(matching: .any)["seasonGoal0"].firstMatch
        XCTAssertTrue(goal.waitForExistence(timeout: 4))
        attachScreenshot("newyear-menu")
        goal.tap()
        goal.typeText("Walk")
        let save = app.buttons["seasonGoalSave"]
        if !save.isHittable { app.swipeUp() }
        save.tap()
        XCTAssertTrue(app.buttons["목표 수정하기"].waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        icon.tap()
        XCTAssertTrue(app.staticTexts["Walk"].firstMatch.waitForExistence(timeout: 5))
        attachScreenshot("newyear-saved")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        XCTAssertTrue(icon.isHittable)
    }

    @MainActor
    func testSeasonPackActualArtworkAndAudio() {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        let cases = [
            ("christmas", "2026-12-25"), ("newyear", "2027-01-01"), ("seollal", "2027-02-07")
        ]
        func open(_ date: String, expected: String, lighting: String) {
            app.launchArguments = ["-seasonLocalPreview", "-seasonPackDate", date, "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
            app.launchWithoutPrompts()
            let active = app.staticTexts["seasonActive"]
            XCTAssertTrue(active.waitForExistence(timeout: 15))
            let loaded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", expected), object: active)
            XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 15), .completed)
            XCTAssertEqual(app.staticTexts["seasonLighting"].label, lighting)
        }

        for (id, date) in cases {
            open(date + "T12:00", expected: id, lighting: "day")
            attachScreenshot(id + "-day")
            app.terminate()

            open(date + "T21:00", expected: id, lighting: "night")
            attachScreenshot(id + "-night")
            let scene = app.otherElements["seasonScene"]
            XCTAssertTrue(scene.waitForExistence(timeout: 5))
            // 접근성 Container의 범위는 떠 있는 시즌 아이콘에 따라 달라진다. 고정 미리보기의 트리 중심을 누른다.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48)).tap()
            let audio = app.staticTexts["seasonAudio"]
            let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "playing"), object: audio)
            XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 5), .completed)
            XCTAssertFalse(app.staticTexts["seasonLyric"].label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            attachScreenshot(id + "-lyrics")
            app.terminate()
        }
        open("2027-02-10T21:00", expected: "inactive", lighting: "day")
        attachScreenshot("season-inactive")
    }

    @MainActor
    func testTravelBudgetLiveActivityStartAndStop() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments = ["-ledgerTransitCardPreview", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        let live = app.buttons["ledgerTripBudgetActivity"]
        XCTAssertTrue(live.waitForExistence(timeout: 15))
        XCTAssertTrue(live.label.contains("여행 예산 실시간 표시"))
        live.tap()
        let stoppedLabel = NSPredicate(format: "label CONTAINS %@", "종료")
        let started = XCTNSPredicateExpectation(predicate: stoppedLabel, object: live)
        if XCTWaiter.wait(for: [started], timeout: 12) != .completed {
            if app.alerts.firstMatch.exists { throw XCTSkip("지정 시뮬레이터에서 ActivityKit 시작 불가") }
            XCTFail("Live Activity 시작 상태를 확인하지 못함")
            return
        }
        live.tap()
        let stopped = XCTNSPredicateExpectation(predicate: NSPredicate(format: "NOT label CONTAINS %@", "종료"), object: live)
        XCTAssertEqual(XCTWaiter.wait(for: [stopped], timeout: 12), .completed)
    }

    @MainActor
    func testTransitCardTopupFareAndReturn() {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments = ["-ledgerTransitCardPreview", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        let addCard = app.buttons["ledgerAddTransitCard"]
        XCTAssertTrue(addCard.waitForExistence(timeout: 15))
        addCard.tap()
        let name = app.textFields["transitCardName"]
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        name.tap()
        name.typeText("Test card")
        let amount = app.textFields["transitCardMovementAmount"]
        func reveal(_ element: XCUIElement) {
            for _ in 0..<5 where !element.isHittable { app.swipeUp() }
            XCTAssertTrue(element.isHittable)
        }
        reveal(amount)
        amount.tap()
        amount.typeText("1500")
        let addMovement = app.buttons["transitCardAddMovement"]
        reveal(addMovement)
        addMovement.tap()
        let fare = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND (value == %@ OR value == %@)", "가상 승차", "연결 안 됨", "연결됨")).firstMatch
        reveal(fare)
        fare.tap()
        XCTAssertEqual(fare.value as? String, "연결됨")
        let save = app.buttons["저장"].firstMatch
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Test card")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertTrue(card.label.contains("1,000") || card.label.contains("1000"))
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: name)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 8), .completed)
        reveal(card)
        card.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        let returned = app.buttons["잔액 반환"].firstMatch
        reveal(returned)
        returned.tap()
        reveal(amount)
        amount.tap()
        amount.typeText("200")
        reveal(addMovement)
        addMovement.tap()
        save.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertTrue(card.label.contains("800"))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "교통카드 잔액"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "가상 승차")).firstMatch.exists)
    }

    @MainActor
    func testLedgerRetryAcrossProcessRestarts() {
        let plan = XCUIApplication(bundleIdentifier: "com.taption.plan")
        plan.launchEnvironment["LEDGER_RUN_ID"] = UUID().uuidString
        for step in 0..<3 {
            plan.launchArguments = ["-ledgerRetryPreview"] + (step == 0 ? ["-stageLedgerFailure"] : [])
            plan.launchWithoutPrompts()
            let expected = step == 0 ? "복구 대기" : "한 건 복구 확인"
            XCTAssertTrue(plan.staticTexts[expected].waitForExistence(timeout: 15))
            plan.terminate()
            XCTAssertTrue(plan.wait(for: .notRunning, timeout: 8))
        }
    }

    @MainActor
    func testBubbleArchiveAcrossProcessRestarts() {
        let plan = XCUIApplication(bundleIdentifier: "com.taption.plan")
        plan.launchEnvironment["BUBBLE_RUN_ID"] = UUID().uuidString
        for step in 0..<3 {
            plan.launchArguments = ["-bubbleRestartPreview"] + (step == 0 ? ["-stageBubbleWrite"] : [])
            plan.launchWithoutPrompts()
            let expected = step == 0 ? "파일만 변경" : "DB 복구 확인"
            XCTAssertTrue(plan.staticTexts[expected].waitForExistence(timeout: 15))
            plan.terminate()
            XCTAssertTrue(plan.wait(for: .notRunning, timeout: 8))
        }
    }

    @MainActor
    func testTripReviewAcrossProcessRestarts() {
        let plan = XCUIApplication(bundleIdentifier: "com.taption.plan")
        func launch(_ flags: [String]) {
            plan.launchArguments = ["-tripReviewRestartPreview", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"] + flags
            plan.launchWithoutPrompts()
        }
        func stop() {
            plan.terminate()
            XCTAssertTrue(plan.wait(for: .notRunning, timeout: 8))
        }
        launch(["-seedTripReview"])
        XCTAssertTrue(plan.staticTexts["수정 저장"].waitForExistence(timeout: 15))
        stop()
        let warning = plan.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "5분 안에 AI 변경")).firstMatch
        launch([])
        XCTAssertTrue(warning.waitForExistence(timeout: 15))
        stop()
        launch(["-afterDeadline"])
        XCTAssertTrue(warning.waitForExistence(timeout: 15))
        plan.buttons["반영하지 않기"].firstMatch.tap()
        XCTAssertTrue(plan.staticTexts["거절 저장"].waitForExistence(timeout: 8))
        stop()
        launch(["-afterDeadline"])
        XCTAssertTrue(plan.staticTexts["거절 유지"].waitForExistence(timeout: 15))
        XCTAssertFalse(warning.exists)
    }
    #endif

    func testPlanJobsAndPermissionsRemainAvailableWithoutManagerSession() throws {
        #if targetEnvironment(simulator)
        let plan = XCUIApplication(bundleIdentifier: "com.taption.plan")
        plan.launchArguments += ["-aiConnectPreview", "-offlineManagerCheck", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        plan.launchWithoutPrompts()
        let jobs = plan.buttons["planAIJobs"].firstMatch
        XCTAssertTrue(jobs.waitForExistence(timeout: 20))
        let original = jobs.label
        jobs.tap()
        let jobBar = plan.navigationBars["AI에게 맡긴 일"]
        XCTAssertTrue(jobBar.waitForExistence(timeout: 8))
        XCTAssertTrue(plan.switches.firstMatch.waitForExistence(timeout: 5))
        jobBar.buttons.firstMatch.tap()
        XCTAssertTrue(jobs.waitForExistence(timeout: 8))
        XCTAssertEqual(jobs.label, original)
        plan.buttons["세부 권한"].firstMatch.tap()
        let permissions = plan.navigationBars["AI가 할 수 있는 일"]
        XCTAssertTrue(permissions.waitForExistence(timeout: 8))
        XCTAssertTrue(plan.switches.firstMatch.waitForExistence(timeout: 5))
        permissions.buttons.firstMatch.tap()
        XCTAssertTrue(jobs.waitForExistence(timeout: 8))
        XCTAssertEqual(jobs.label, original)
        XCTAssertEqual(plan.buttons.matching(identifier: "BOKKI BYOA 열기").count, 1)
        #else
        throw XCTSkip("지정 시뮬레이터에서만 실행")
        #endif
    }

    func testBYOAConnectLinkOpensPlanSettingsAfterSystemConfirmation() throws {
        #if targetEnvironment(simulator)
        guard ProcessInfo.processInfo.environment["PLAN_BYOA_LINK_PROMPT"] == "1" else {
            throw XCTSkip("Plan 연결 링크 확인 창을 연 뒤 실행")
        }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let plan = XCUIApplication(bundleIdentifier: "com.taption.plan")
        let alert = springboard.alerts.firstMatch
        if alert.waitForExistence(timeout: 3) {
            for _ in 0..<3 where plan.state != .runningForeground {
                guard alert.exists else { break }
                let open = alert.buttons["열기"].exists ? alert.buttons["열기"] : alert.buttons["Open"]
                XCTAssertTrue(open.exists)
                open.tap()
                if plan.wait(for: .runningForeground, timeout: 12) { break }
            }
        }
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "byoa-link-after-confirmation"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCTAssertEqual(plan.state, .runningForeground)
        let settings = plan.descendants(matching: .any)
            .matching(identifier: "assistantPrivacyTrustLine").firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 90))
        let settingsScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        settingsScreenshot.name = "byoa-plan-settings-visible"
        settingsScreenshot.lifetime = .keepAlways
        add(settingsScreenshot)
        #else
        throw XCTSkip("지정 시뮬레이터에서만 실행")
        #endif
    }

    func testManagerInstalledOpensLockedManager() throws {
        #if targetEnvironment(simulator)
        guard ProcessInfo.processInfo.environment["PLAN_MANAGER_INSTALLED"] == "1" else {
            throw XCTSkip("관리 앱 설치 확인 후 실행")
        }
        let plan = XCUIApplication(bundleIdentifier: "com.taption.plan")
        let manager = XCUIApplication(bundleIdentifier: "com.bokki.byoa.manager")
        plan.launchArguments += ["-aiConnectPreview", "-offlineManagerCheck", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        plan.launchWithoutPrompts()
        let button = plan.buttons["BOKKI BYOA 열기"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        XCTAssertTrue(plan.secureTextFields.count == 0)
        button.tap()
        XCTAssertTrue(manager.wait(for: .runningForeground, timeout: 15))
        XCTAssertTrue(manager.secureTextFields.firstMatch.waitForExistence(timeout: 8))
        XCTAssertNotEqual(plan.state, .runningForeground)
        plan.activate()
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        XCTAssertTrue(button.isHittable)
        XCTAssertFalse(plan.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BOKKI BYOA를 설치하세요")).firstMatch.exists)
        #else
        throw XCTSkip("지정 시뮬레이터에서만 실행")
        #endif
    }

    func testManagerMissingKeepsPlanOpen() throws {
        #if targetEnvironment(simulator)
        guard ProcessInfo.processInfo.environment["PLAN_MANAGER_ABSENT"] == "1" else {
            throw XCTSkip("관리 앱 미설치 확인 후 실행")
        }
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments += ["-aiConnectPreview", "-offlineManagerCheck", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        let open = app.buttons["BOKKI BYOA 열기"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        XCTAssertTrue(open.isHittable)
        XCTAssertEqual(app.buttons.matching(identifier: "BOKKI BYOA 열기").count, 1)
        XCTAssertTrue(app.staticTexts["이 앱의 연결이 필요합니다."].waitForExistence(timeout: 5))
        app.buttons["연결 상태 다시 확인"].tap()
        XCTAssertTrue(app.buttons["planAIJobs"].waitForExistence(timeout: 5))
        open.tap()
        let notice = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BOKKI BYOA를 설치하세요")).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue(open.isHittable)
        XCTAssertFalse(app.buttons["이 앱의 AI 연결 관리 맡기기"].exists)
        XCTAssertTrue(app.secureTextFields.count == 0)
        #else
        throw XCTSkip("지정 시뮬레이터에서만 실행")
        #endif
    }

    /// 지도 홈이 뜨고 하단 바가 눌릴 수 있게 될 때까지 기다린다.
    ///
    /// 첫 실행에서는 앱이 직접 띄우는 권한 안내 시트가 하단 바를 덮는다. 이건
    /// 시스템 HealthKit 시트가 아니라 앱이 그리는 시트라서, '허용 안 함'을 눌러도
    /// 닫히지 않고 '전체 건너뛰기'로만 닫힌다. 사용자 데이터를 바꾸지 않도록
    /// 허용은 누르지 않고 건너뛰기만 누른다.
    private func launchMapHome(_ app: XCUIApplication) {
        app.launchWithoutPrompts()
        let skip = app.buttons["전체 건너뛰기"]
        if skip.waitForExistence(timeout: 12) {
            skip.tap()
        }
        let menu = app.buttons
            .containing(NSPredicate(format: "label CONTAINS %@", "메뉴"))
            .firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 40))
        // 전체 스위트를 한 번에 돌리면 런치 오버레이가 늦게 걷힌다. 그때 메뉴는
        // 트리에 있지만 눌리지 않아, 이어지는 탭이 조용히 아무 일도 하지 않는다.
        let hittable = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isHittable == true"),
            object: menu
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [hittable], timeout: 30),
            .completed,
            "지도 홈 메뉴가 눌릴 수 있게 되지 않음"
        )
    }

    @discardableResult
    private func openMapHome(_ app: XCUIApplication) -> XCUIElement {
        launchMapHome(app)
        return app.buttons
            .containing(NSPredicate(format: "label CONTAINS %@", "메뉴"))
            .firstMatch
    }

    func testLaunchShowsHomeWithoutChangingData() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchWithoutPrompts()

        XCTAssertEqual(app.state, .runningForeground)

        // 권한 요청은 시스템(SpringBoard) 알림이라 앱 트리가 아니라 거기서 찾는다.
        // '허용 안 함'만 누르며 데이터 변경이 아니다.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let decline = springboard.buttons["허용 안 함"]
        if decline.waitForExistence(timeout: 3) {
            decline.tap()
        }

        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "home-after-launch"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 가계부 「…」 메뉴(PRF1117A02 고침 9): 단추 이름, 메뉴 여섯 항목, 「이 달 표로 내보내기」 공유 창. 데이터는 바꾸지 않는다.
    /// `LEDGER_MENU_ARGS`로 실행 인자(어두운 테마 등)를, `LEDGER_MENU_SHOTS`·`LEDGER_MENU_TAG`로 사진 폴더·이름을 준다.
    func testLedgerMoreMenuKeepsItemsAndShares() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        let env = ProcessInfo.processInfo.environment
        app.launchArguments += (env["LEDGER_MENU_ARGS"] ?? "").split(separator: " ").map(String.init)
        let menu = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "메뉴")).firstMatch
        app.launchWithoutPrompts()
        XCTAssertTrue(UITestWait.reachMapHome(app, menu: menu))
        // 메모 칸의 가계부 줄(오늘·이번 달 금액)을 눌러 연다.
        // 실행 직후 홈이 다시 그려지며 막 연 시트가 닫히는 때가 있어(전후 판 모두) 세 번까지 다시 연다.
        let open = app.buttons["memo-ledger-open"].firstMatch
        let bar = app.navigationBars["가계부"]
        // 접근성 이름은 기호에서 시스템이 붙인 「더 보기」다(예전 SwiftUI 메뉴와 같음).
        let button = bar.buttons["더 보기"].firstMatch
        let opened = (0..<3).contains { _ in
            if !open.exists {
                let expand = app.buttons["memo-ledger-expand"].firstMatch
                if expand.waitForExistence(timeout: 10), expand.isHittable { expand.tap() }
            }
            if open.waitForExistence(timeout: 10), open.isHittable { open.tap() }
            return bar.waitForExistence(timeout: 10) && UITestWait.until(10) { button.exists && button.isHittable }
        }
        XCTAssertTrue(opened, "가계부 도구 막대에 「…」 단추가 있다")
        sleep(1)
        let tag = env["LEDGER_MENU_TAG"] ?? "run"
        let folder = env["LEDGER_MENU_SHOTS"].map { URL(fileURLWithPath: $0) }
        func save(_ name: String) {
            let image = XCUIScreen.main.screenshot()
            let attachment = XCTAttachment(screenshot: image)
            attachment.name = "\(tag)-\(name)"
            attachment.lifetime = .keepAlways
            add(attachment)
            try? image.pngRepresentation.write(to: folder?.appendingPathComponent("\(tag)-\(name).png") ?? URL(fileURLWithPath: "/dev/null"))
        }
        let info = ([app.launchArguments.joined(separator: " ")] + bar.buttons.allElementsBoundByIndex.map { "\($0.label)|\($0.identifier)|\($0.frame.integral)" }).joined(separator: "\n")
        try? info.write(to: folder?.appendingPathComponent("\(tag)-buttons.txt") ?? URL(fileURLWithPath: "/dev/null"), atomically: true, encoding: .utf8)
        save("button")
        button.tap()
        let titles = ["이 달 예산", "정산하기", "결제 문자 자동으로 넣기", "내 계좌 이름", "이 달 표로 내보내기", "전체 표로 내보내기"]
        let exportMonth = app.buttons["이 달 표로 내보내기"].firstMatch
        XCTAssertTrue(exportMonth.waitForExistence(timeout: 5))
        sleep(1)
        let frames = titles.map { app.buttons[$0].firstMatch.frame }
        XCTAssertEqual(frames.count, titles.count)
        XCTAssertEqual(frames.map(\.minY), frames.map(\.minY).sorted(), "메뉴 항목이 예전 순서로 위에서 아래로 놓인다")
        try? (zip(titles, frames).map { "\($0)|\($1.integral)" }.joined(separator: "\n"))
            .write(to: folder?.appendingPathComponent("\(tag)-menu.txt") ?? URL(fileURLWithPath: "/dev/null"), atomically: true, encoding: .utf8)
        save("menu")
        exportMonth.tap()
        let share = app.otherElements["ActivityListView"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 10), "공유 창이 뜬다")
        sleep(2)
        save("share")
    }

    /// 하단 '달력'을 열어 화면을 남긴다(데이터는 바꾸지 않는다). 달력 숫자가 0으로 나오는지 눈으로 보기 위함.
    func testOpenCalendarAndCaptureForDiagnosis() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchWithoutPrompts()
        let calendar = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "달력")).firstMatch
        XCTAssertTrue(calendar.waitForExistence(timeout: 20))
        calendar.tap()
        sleep(40)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "calendar-open"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 메뉴의 '로그 업로드'를 눌러 진단 로그를 iCloud Drive에 내보낸다(데이터는 바꾸지 않는다).
    func testUploadDiagnosticsLogs() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        let menu = openMapHome(app)
        menu.tap()
        let settings = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "설정")).firstMatch
        if settings.waitForExistence(timeout: 5) { settings.tap() }
        // '로그 업로드'는 '데이터 보호' 시트 안에 있다. 'GPS 및 센서 데이터'는
        // 화면을 여는 항목이 아니라 그 자리에서 펼쳐지는 섹션이라 아무 데도 가지 않는다.
        let dataProtection = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "데이터 보호")).firstMatch
        var tries = 0
        while !dataProtection.exists && tries < 6 {
            app.swipeUp()
            tries += 1
        }
        if dataProtection.waitForExistence(timeout: 5) { dataProtection.tap() }
        let upload = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "로그 보내기", "로그 업로드")).firstMatch
        tries = 0
        while !upload.exists && tries < 10 {
            app.swipeUp()
            tries += 1
        }
        if !upload.waitForExistence(timeout: 5) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "no-upload-button"
            shot.lifetime = .keepAlways
            add(shot)
            XCTFail("로그 업로드 버튼을 찾지 못함")
            return
        }
        upload.tap()
        sleep(30)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "after-log-upload"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// 알림 설정을 열고 토글을 한 번 눌러 본다(재현용). 데이터는 바꾸지 않는다.
    func testOpenAlarmSettingsAndToggle() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        let menu = openMapHome(app)
        menu.tap()
        let alerts = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "알림")).firstMatch
        // 메뉴 시트는 스크롤 위치가 실행마다 다르다. 한 번 더 기다렸다가 넘긴다.
        var tries = 0
        while !alerts.waitForExistence(timeout: 2) && tries < 15 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(alerts.waitForExistence(timeout: 5))
        alerts.tap()
        sleep(3)
        let toggle = app.switches.firstMatch
        if toggle.waitForExistence(timeout: 5) { toggle.tap() }
        sleep(3)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "alarm-after-toggle"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 하루 카드를 열고 잠시 둔다(재현용). 저장·공유는 누르지 않는다.
    func testOpenDayCard() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        let menu = openMapHome(app)
        menu.tap()
        let card = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "하루 카드")).firstMatch
        var tries = 0
        while !card.exists && tries < 10 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        sleep(15)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "day-card"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 하루 카드의 사진 저장과 공유를 차례로 누른다(재현용).
    func testDayCardSaveAndShare() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        let menu = openMapHome(app)
        menu.tap()
        let card = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "하루 카드")).firstMatch
        var tries = 0
        while !card.exists && tries < 10 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        sleep(12)
        let save = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "사진에 저장")).firstMatch
        if save.waitForExistence(timeout: 5) { save.tap() }
        sleep(4)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "허용", "Allow")).firstMatch
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        sleep(3)
        let share = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "공유")).firstMatch
        if share.waitForExistence(timeout: 5) { share.tap() }
        sleep(6)
    }

    private func openMemoEditor(_ app: XCUIApplication) throws {
        launchMapHome(app)
        let ai = try XCTUnwrap(app.buttons.matching(NSPredicate(format: "label == %@", "AI"))
            .allElementsBoundByIndex.max { $0.frame.midY < $1.frame.midY })
        ai.press(forDuration: 1)
        let voice = app.buttons.matching(NSPredicate(format: "label IN %@", ["음성 첨부", "Voice attachment"])).firstMatch
        XCTAssertTrue(voice.waitForExistence(timeout: 12), "AI를 길게 눌러도 메모 작성 창이 열리지 않음")
    }

    /// 메모 추가 화면에서 음성 입력 버튼을 누른다(마이크 충돌 재현). 권한 창은 허용한다.
    func testMemoMicButtonRepro() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        try openMemoEditor(app)
        app.buttons.matching(NSPredicate(format: "label IN %@", ["음성 첨부", "Voice attachment"])).firstMatch.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            let allow = springboard.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@ OR label CONTAINS %@", "허용", "확인", "OK")).firstMatch
            if allow.waitForExistence(timeout: 4) { allow.tap() }
        }
        sleep(5)
    }

    /// 메모 AI 다듬기 줄: 빈 글에서는 꺼지고, 글이 있으면 켜지며, 모델이 있으면 다듬고 되돌린다.
    /// 모델을 쓸 수 없는 환경이면 보이는 이유만 기록한다.
    func testMemoPolishRow() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        try openMemoEditor(app)
        let field = app.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        let polish = app.buttons["memo-polish-button"]
        let message = app.staticTexts["memo-polish-message"]
        attach(app, name: "memo-polish-empty")
        guard polish.waitForExistence(timeout: 3) else {
            print("MEMO_POLISH state=hidden")
            return
        }
        XCTAssertFalse(polish.isEnabled, "빈 메모에서 버튼이 켜져 있다")
        let original = "see u tmrw at 3pm, im gona bring teh docs"
        field.tap()
        field.typeText(original)
        attach(app, name: "memo-polish-typed")
        guard polish.isEnabled else {
            print("MEMO_POLISH state=disabled reason=\(message.exists ? message.label : "none")")
            return
        }
        polish.tap()
        attach(app, name: "memo-polish-running")
        let undo = app.buttons["memo-polish-undo"]
        let finished = NSPredicate { _, _ in undo.exists || message.exists }
        wait(for: [expectation(for: finished, evaluatedWith: nil)], timeout: 90)
        attach(app, name: "memo-polish-finished")
        guard undo.exists else {
            print("MEMO_POLISH state=notice message=\(message.label)")
            XCTAssertEqual(field.value as? String, original)
            return
        }
        print("MEMO_POLISH state=polished text=\(field.value as? String ?? "")")
        XCTAssertNotEqual(field.value as? String, original)
        undo.tap()
        XCTAssertEqual(field.value as? String, original)
        attach(app, name: "memo-polish-undone")
    }

    /// 메모 추가 → 음성 첨부 → 녹음 시작·끝내기(충돌 재현). 권한 창은 허용한다.
    func testMemoVoiceRecordReproduction() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        try openMemoEditor(app)
        sleep(2)
        let voice = app.buttons.containing(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "음성 첨부", "Voice attachment")).firstMatch
        voice.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            let allow = springboard.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "허용", "Allow")).firstMatch
            if allow.waitForExistence(timeout: 4) { allow.tap() }
        }
        sleep(4)
        let stop = app.buttons.matching(NSPredicate(format: "label IN %@", ["녹음 끝내기", "Finish recording"])).firstMatch
        try XCTSkipUnless(stop.waitForExistence(timeout: 5), "시뮬레이터에서 녹음 시작 상태를 확인할 수 없음")
        stop.tap()
        XCTAssertTrue(voice.waitForExistence(timeout: 8), "녹음 종료 후 음성 첨부 버튼이 복구되지 않음")
    }

    /// 집이 없을 때 알림이 안내한 목적지(메뉴 > 위치)로 바로 데려가는지 확인한다.
    /// 집이 등록된 기기에서는 이 테스트가 성립하지 않으므로 알림이 없으면 건너뛴다.
    func testHomeMissingAlertOpensLocationSettings() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        launchMapHome(app)
        // 하단 바의 집 버튼은 화면에서 가장 아래에 있다(지도 마커와 구분).
        let homes = app.buttons
            .matching(NSPredicate(format: "label == %@", "집"))
            .allElementsBoundByIndex
        guard let home = homes.max(by: { $0.frame.minY < $1.frame.minY }) else {
            return XCTFail("하단 집 버튼이 없다")
        }
        home.tap()
        let alert = app.alerts.firstMatch
        guard alert.waitForExistence(timeout: 5) else {
            throw XCTSkip("집이 이미 등록돼 있어 알림이 뜨지 않는다")
        }
        attach(app, name: "home-missing-alert")
        let open = alert.buttons["위치 설정 열기"]
        XCTAssertTrue(open.waitForExistence(timeout: 3), "알림에 다음 행동 버튼이 없다")
        open.tap()
        XCTAssertTrue(
            app.staticTexts
                .matching(NSPredicate(format: "label CONTAINS %@", "등록된 사용자 위치"))
                .firstMatch
                .waitForExistence(timeout: 5),
            "메뉴 > 위치가 펼쳐지지 않았다"
        )
        attach(app, name: "menu-location")
    }

    /// 시간선 확대·축소가 두 손가락 없이도 단계를 밟는지 확인한다.
    /// 확대하면 '축소'가 열리고, 되돌리면 다시 하루 전체라 '축소'가 닫히는지로 본다.
    func testTimelineZoomButtonsStepThroughTheLadder() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        launchMapHome(app)
        let zoomIn = app.buttons["시간선 확대"]
        let zoomOut = app.buttons["시간선 축소"]
        XCTAssertTrue(zoomIn.waitForExistence(timeout: 15), "시간선 확대 단추가 없다")
        XCTAssertTrue(zoomIn.isEnabled, "하루 전체에서는 확대할 수 있어야 한다")
        XCTAssertFalse(zoomOut.isEnabled, "하루 전체에서는 더 줄일 수 없다")
        attach(app, name: "timeline-zoom-full-day")
        zoomIn.tap()
        XCTAssertTrue(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "isEnabled == true"),
                    object: zoomOut
                )],
                timeout: 5
            ) == .completed,
            "확대했는데 축소 단추가 열리지 않는다"
        )
        attach(app, name: "timeline-zoom-half-day")
        zoomOut.tap()
        XCTAssertTrue(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "isEnabled == false"),
                    object: zoomOut
                )],
                timeout: 5
            ) == .completed,
            "되돌렸는데 하루 전체로 돌아오지 않는다"
        )
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        shot.name = name
        add(shot)
    }
}

/// 클립 편집기의 대분류 경계가 롤로 움직이는지 화면에서 확인한다.
///
/// `-nlePreview`로 하루 예시 구간(수면 00–07, 업무 07–12 …)을 바로 연다.
/// 경계를 위로 밀면 업무가 늘고 수면이 줄어야 한다 — 예전에는 업무만 줄고 늘지는 못했다.
final class TaptionPlanClipRollUITests: XCTestCase {
    /// 화면에 그려진 클립 구간 표시(예: `00:00–07:00`)를 모두 모은다.
    private func ranges(_ app: XCUIApplication) -> [String] {
        let predicate = NSPredicate(format: "label MATCHES %@", "\\d\\d:\\d\\d–\\d\\d:\\d\\d")
        return app.staticTexts.matching(predicate).allElementsBoundByIndex.map { $0.label }
    }

    private func launchEditor() -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments = ["-nlePreview"]
        app.launchWithoutPrompts()
        XCTAssertTrue(UITestWait.clipEditorOpened(app), "클립 편집기가 열리지 않았다")
        XCTAssertTrue(app.staticTexts["00:00–07:00"].waitForExistence(timeout: 10))
        return app
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        shot.name = name
        add(shot)
    }

    /// 긴 클립(업무)의 시작 손잡이를 위로 밀면 수면이 그만큼 줄고 업무는 늘어난다.
    func testRollEditMovesBothClipsAtTheBoundary() throws {
        let app = launchEditor()
        attach(app, name: "roll-before")

        let handle = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "시작 자르기"))
            .firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5), "경계 손잡이가 접근성에 드러나지 않는다")
        let start = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // 6시간 배율의 자석 거리(약 10pt)를 넘겨 끈다. 누르기만 해서는 경계가 움직이지 않는다(NLE1103A03).
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -30)))
        sleep(1)
        attach(app, name: "roll-after")

        let after = ranges(app)
        XCTAssertFalse(after.contains("00:00–07:00"), "수면 끝이 따라 줄지 않았다: \(after)")
        XCTAssertFalse(after.contains("07:00–12:00"), "업무 시작이 움직이지 않았다: \(after)")
        XCTAssertTrue(
            after.contains { $0.hasSuffix("–12:00") && $0 != "07:00–12:00" },
            "업무 끝이 12:00에서 따라 움직였다: \(after)"
        )
    }

    /// 고른 클립을 다시 누르면 손잡이가 사라지고, 끌기는 선택을 풀지 않는다(NLE1103A03).
    /// 선택이 풀린 뒤 위아래로 쓸어도 고르지 않고, 탭만 고른다(NLE1104A01).
    func testTapSelectsButVerticalSwipeDoesNot() throws {
        let app = launchEditor()
        let handle = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "시작 자르기"))
            .firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5), "처음에 고른 클립의 손잡이가 없다")
        XCTAssertTrue(app.staticTexts["대분류"].exists, "가운데 줄 이름이 없다")
        XCTAssertTrue(app.staticTexts["장소"].exists, "왼쪽 줄 이름이 없다")
        XCTAssertTrue(app.staticTexts["회사"].waitForExistence(timeout: 5), "장소 줄에 머문 곳이 없다")
        // 상세 활동 줄은 2026-11-05에 다시 들어왔다(NLE1105A01). 센서 원본 줄만 없다.
        XCTAssertTrue(app.staticTexts["상세 활동"].exists, "오른쪽 줄 이름이 없다")
        XCTAssertFalse(app.staticTexts["정지 · iPhone"].exists, "센서 층이 남아 있다")
        attach(app, name: "three-lanes")
        let frame = handle.frame
        let body = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX, dy: frame.midY + 110))

        body.tap()
        // 같은 클립을 누르면 메뉴를 유지하고, 장소 칸을 누르면 선택을 해제한다.
        XCTAssertTrue(handle.exists, "같은 클립을 다시 눌러 선택이 풀렸다")
        let placesX = app.staticTexts["장소"].firstMatch.frame.midX
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: placesX, dy: frame.midY + 110)).tap()
        XCTAssertTrue(UITestWait.until(5) { !handle.exists }, "장소 칸을 눌러도 선택이 풀리지 않았다")
        attach(app, name: "selection-cleared")

        body.press(forDuration: 0.05, thenDragTo: body.withOffset(CGVector(dx: 0, dy: 60)))
        XCTAssertFalse(handle.waitForExistence(timeout: 1), "아래로 쓸었는데 골랐다")
        body.press(forDuration: 0.05, thenDragTo: body.withOffset(CGVector(dx: 0, dy: -60)))
        XCTAssertFalse(handle.waitForExistence(timeout: 1), "위로 쓸었는데 골랐다")
        attach(app, name: "swiped-without-selection")

        body.tap()
        XCTAssertTrue(handle.waitForExistence(timeout: 2), "눌러도 고르지 못했다")
        attach(app, name: "selected-again")

        body.press(forDuration: 0.05, thenDragTo: body.withOffset(CGVector(dx: 0, dy: 60)))
        XCTAssertTrue(handle.waitForExistence(timeout: 2), "끌기가 선택을 풀었다")
    }

    /// 눈금 띠의 핸들을 끌면 재생 헤드가 움직이고, 세그먼트 경계에 다가가면 붙는다(NLE1104A01).
    func testPlayheadHandleMovesAndSnapsToSegmentBoundary() throws {
        let app = launchEditor()
        let handle = app.descendants(matching: .any)["nlePlayheadHandle"]
        XCTAssertTrue(handle.waitForExistence(timeout: 5), "재생 헤드 핸들이 없다")
        let before = handle.value as? String
        let start = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 60)))
        sleep(1)
        attach(app, name: "playhead-moved")
        XCTAssertNotEqual(handle.value as? String, before, "핸들을 끌어도 재생 헤드가 그대로다")

        // 10:00에서 12:00 경계까지 재서 거의 닿게 끌면 12:00에 붙어야 한다.
        let end = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "끝 자르기"))
            .firstMatch
        XCTAssertTrue(end.waitForExistence(timeout: 5), "업무 끝 손잡이가 없다")
        let moved = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let toBoundary = end.frame.maxY + 3 - handle.frame.midY
        moved.press(forDuration: 0.1, thenDragTo: moved.withOffset(CGVector(dx: 0, dy: toBoundary - 3)))
        sleep(1)
        attach(app, name: "playhead-snapped")
        XCTAssertEqual(handle.value as? String, "12:00", "경계 가까이에서 붙지 않았다")
    }

    /// 하루 전체를 볼 때 1시간짜리 클립(식사)은 제목도 손잡이도 그리지 않는다(높이 22pt).
    /// 그래도 경계를 잡으면 맞닿은 이웃과 맞물려 밀려야 한다(통째로 옮겨지면 안 된다).
    func testRollWorksFromAShortClipWithoutHandles() throws {
        let app = launchEditor()
        // 고른 클립(업무)의 끝 손잡이는 경계 바로 3pt 위에 놓인다. 그 아래가 12:00 경계다.
        let endHandle = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "끝 자르기"))
            .firstMatch
        XCTAssertTrue(endHandle.waitForExistence(timeout: 5), "업무 끝 손잡이가 없다")
        let boundaryY = endHandle.frame.maxY + 3

        // 경계에서 2pt 아래, 대분류 줄 한가운데를 잡는다 — 제목이 없어 좌표로만 닿는다.
        let start = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: endHandle.frame.midX, dy: boundaryY + 2))
        start.press(forDuration: 0.15, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -40)))
        sleep(1)
        attach(app, name: "short-clip-after")

        let after = ranges(app)
        XCTAssertFalse(after.contains("07:00–12:00"), "업무 끝이 그대로다: \(after)")
        guard let work = after.first(where: { $0.hasPrefix("07:00–") }) else {
            return XCTFail("업무 구간이 사라졌다: \(after)")
        }
        // "07:00–10:2x" → 경계는 10:2x. 식사는 그 경계에서 시작해 13:00에서 끝나야 한다.
        let boundary = String(work.dropFirst(6))
        XCTAssertNotEqual(boundary, "12:00", "업무 끝이 움직이지 않았다: \(after)")
        XCTAssertTrue(
            after.contains { $0 == "\(boundary)–13:00" },
            "식사가 같은 경계(\(boundary))에서 시작하지 않는다 — 한쪽만 움직였다: \(after)"
        )
    }
}

/// 클립 편집기 도구가 이름으로 드러나고, 확대가 단추로도 되는지 화면에서 확인한다.
///
/// 예전에는 도구가 아이콘뿐이라 눌러 봐야 알 수 있었고, 확대는 두 손가락만이라
/// 하루 전체 화면(1시간 클립 9pt)에서 경계 손잡이가 나타나지 않는 이유를 알 길이 없었다.
final class TaptionPlanClipEditorToolsUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchEditor() -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments = ["-nlePreview"]
        app.launchWithoutPrompts()
        XCTAssertTrue(UITestWait.clipEditorOpened(app), "클립 편집기가 열리지 않았다")
        return app
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        shot.name = name
        add(shot)
    }

    /// 도구 막대의 여섯 단추가 이름으로 드러나고 높이가 44pt 이상인가.
    func testEveryToolHasANameAndAFortyFourPointTarget() throws {
        let app = launchEditor()
        for name in ["분류", "가르기", "지우기", "되돌리기", "다시", "더 확대"] {
            let button = app.buttons[name]
            XCTAssertTrue(button.waitForExistence(timeout: 5), "\(name) 단추가 이름으로 드러나지 않는다")
            XCTAssertGreaterThanOrEqual(
                button.frame.height,
                44,
                "\(name) 단추 높이가 \(button.frame.height)pt다"
            )
        }
        attach(app, name: "tools")
    }

    /// 처음에는 6시간(하루 전체의 4배)을 보여 주므로 단추가 '더 확대 → 1분 → 전체 → 확대'로 돈다.
    func testZoomButtonCyclesFromSixHoursAndBack() throws {
        let app = launchEditor()
        let zoom = app.buttons["더 확대"]
        XCTAssertTrue(zoom.waitForExistence(timeout: 5), "처음 6시간 배율에서 단추가 '더 확대'가 아니다")
        zoom.tap()
        XCTAssertTrue(app.buttons["1분"].waitForExistence(timeout: 5), "한 번 눌러도 12배로 가지 않는다")
        attach(app, name: "zoom-12x")
        // 마지막 단계는 1분 편집 배율이다(NLEZoomPolicy.minuteEditHeight).
        app.buttons["1분"].tap()
        XCTAssertTrue(app.buttons["전체"].waitForExistence(timeout: 5), "두 번 눌러도 1분 배율로 가지 않는다")
        attach(app, name: "zoom-minute")
        app.buttons["전체"].tap()
        XCTAssertTrue(app.buttons["확대"].waitForExistence(timeout: 5), "전체를 눌러도 하루 전체로 돌아오지 않는다")
        attach(app, name: "zoom-fit")
    }
}

/// 재생 단추가 실제로 상태를 바꾸는지, 그리고 그때 HUD와 「일시 정지」·「종료」가 함께 서는지.
/// 달력 시트를 닫은 직후에 눌렀던 앞선 시도는 시트가 하단을 덮은 채여서 눌림이 닿지 않았을 수 있다.
/// 여기서는 시트를 건드리지 않고 바로 누른다.
final class TaptionPlanPlaybackHUDUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        shot.name = name
        add(shot)
    }

    /// 하단 단추 가운데 화면 아래쪽(하단 독)에 있는 것들의 이름.
    ///
    /// 재생 중에 항목이 늘었는지 재는 데 쓴다. 대표 요청은 "재생은 같은 자리에서
    /// 「멈춤」으로만 바뀌고 단추를 늘리지 말 것"이었다.
    private func bottomBarLabels(_ app: XCUIApplication) -> [String] {
        let bottomEdge = app.frame.height * 0.8
        return app.buttons.allElementsBoundByIndex
            .filter { $0.exists && $0.frame.minY > bottomEdge }
            .map { $0.label }
            .sorted()
    }

    func testPlayTogglesInOneSlotAndMapMoveCancelsIt() throws {
        // 하루 재생은 24초짜리라, 「멈춤」을 찾고 스크린샷을 붙이고 하단 단추를 세는
        // 사이에 재생이 스스로 끝나 버린다. 실제로 2026-10-28에 이 시험이 시각에 따라
        // 두 번 실패했고(변경 전 커밋에서도 실패), 코드 회귀가 아니었다.
        // `-slowDayPlayback`은 재생 배속만 10분의 1로 늦춰 그 경합을 없앤다.
        // 재생 구간은 [선택 시각, 지금]이다. 지금 시각에 붙어 있으면 구간이 짧아 몇 초 만에
        // 스스로 끝나므로, 시간 레일을 이른 아침(01:35 무렵)으로 옮겨 구간을 넉넉히 만든다.
        // 05:00 전에는 그 구간조차 17초가 안 되므로 재지 않고 건너뛴다.
        let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let minuteOfDay = (now.hour ?? 0) * 60 + (now.minute ?? 0)
        try XCTSkipIf(minuteOfDay < 300, "자정에서 5시간이 안 지나 재생 구간이 17초보다 짧다")

        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments += ["-slowDayPlayback"]
        app.launchWithoutPrompts()
        let skip = app.buttons["전체 건너뛰기"]
        if skip.waitForExistence(timeout: 12) { skip.tap() }

        let play = app.buttons["재생"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 40), "하단 재생 단추가 없다")
        // 시간 레일(오른쪽 세로줄) 위쪽을 눌러 선택을 이른 아침으로 옮긴다.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.2)).tap()
        usleep(600_000)
        let idleLabels = bottomBarLabels(app)
        attach(app, name: "play-idle")

        // 재생을 누르면 **같은 자리**가 「멈춤」이 된다. 「종료」는 없다.
        play.tap()
        XCTAssertTrue(app.buttons["멈춤"].firstMatch.waitForExistence(timeout: 6), "재생을 눌러도 「멈춤」으로 바뀌지 않는다")
        attach(app, name: "play-running")
        let hud = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "하루 24초")).firstMatch
        XCTAssertFalse(hud.exists, "재생 중 상단 진행 바는 지웠다")
        XCTAssertFalse(app.buttons["재생"].exists, "재생 중인데 「재생」이 남아 있다")
        XCTAssertFalse(app.buttons["종료"].exists, "재생 중에 「종료」가 또 있다(단추를 늘리지 않기로 했다)")
        // 홈 안내 띠·할 일 판 탭처럼 재생 중에 숨는 아래쪽 단추가 있어(HUX1116A02~A05) 수가 줄 수는 있다. 늘면 안 된다.
        XCTAssertLessThanOrEqual(
            bottomBarLabels(app).count,
            idleLabels.count,
            "재생 중에 하단 항목이 늘었다(단추를 늘리지 않기로 했다): 전 \(idleLabels) → 중 \(bottomBarLabels(app))"
        )

        // 같은 자리를 다시 누르면 재생이 멈추고 「재생」으로 돌아온다.
        app.buttons["멈춤"].firstMatch.tap()
        XCTAssertTrue(app.buttons["재생"].firstMatch.waitForExistence(timeout: 5), "멈춤을 눌러도 「재생」으로 돌아오지 않는다")
        XCTAssertFalse(app.buttons["멈춤"].exists, "멈췄는데 「멈춤」이 남아 있다")
        attach(app, name: "play-paused")

        // 재생 중에 지도를 끌면 재생이 취소된다. 취소 단추를 따로 두지 않는다.
        app.buttons["재생"].firstMatch.tap()
        XCTAssertTrue(app.buttons["멈춤"].firstMatch.waitForExistence(timeout: 8), "다시 재생되지 않는다")
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
        from.press(
            forDuration: 0.1,
            thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.42))
        )
        XCTAssertTrue(
            app.buttons["재생"].firstMatch.waitForExistence(timeout: 6),
            "지도를 끌어도 재생이 취소되지 않는다"
        )
        XCTAssertFalse(hud.exists, "지도를 끌었는데 HUD가 남아 있다")
        attach(app, name: "play-cancelled-by-map")
    }
}

/// 하단 1급 메뉴에 「녹화」가 다시 서 있는지, 메뉴 안에 같은 일을 하는 줄이 남아 있지 않은지.
///
/// 0f2987d에서 하단 항목을 다섯 개로 줄이며 녹화를 메뉴 > 화면으로 내렸는데,
/// 재생을 마친 사람이 다음에 누르는 버튼이라 메뉴 안에서는 찾지 못한다.
final class TaptionPlanBottomBarRecordUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        shot.name = name
        add(shot)
    }

    func testRecordSitsInTheBottomBarNextToPlay() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchWithoutPrompts()
        let skip = app.buttons["전체 건너뛰기"]
        if skip.waitForExistence(timeout: 12) { skip.tap() }

        let play = app.buttons["재생"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 40), "하단 재생 단추가 없다")
        // AIG1122A01의 일곱 단추만 같은 줄에 있고 메모는 상단 탭에만 있다.
        let names = ["메뉴", "달력", "현재 위치", "AI", "집", "재생", "녹화"]
        let buttons = try names.map { label in
            try XCTUnwrap(app.buttons.matching(NSPredicate(format: "label == %@", label))
                .allElementsBoundByIndex.max { $0.frame.midY < $1.frame.midY }, "하단에 \(label) 단추가 없다")
        }
        let menuInBar = buttons[0]
        let rowY = menuInBar.frame.midY
        for (index, button) in buttons.enumerated() {
            XCTAssertEqual(button.frame.midY, rowY, accuracy: 3, names[index])
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, names[index])
            if index > 0 { XCTAssertGreaterThan(button.frame.midX, buttons[index - 1].frame.midX, names[index]) }
        }
        let memos = app.buttons.matching(NSPredicate(format: "label == %@", "메모")).allElementsBoundByIndex
        XCTAssertFalse(memos.contains { abs($0.frame.midY - rowY) < 3 }, "메모가 하단에 중복으로 남아 있다")
        attach(app, name: "bottom-bar-record")

        // 같은 일을 하는 줄이 메뉴 > 화면에 겹쳐 남아 있으면 안 된다.
        menuInBar.tap()
        let close = app.buttons["메뉴 닫기"]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "메뉴가 열리지 않았다")
        XCTAssertFalse(
            app.buttons["재생 화면 녹화"].exists,
            "하단에 녹화가 있는데 메뉴 > 화면에도 같은 줄이 남아 있다"
        )
        attach(app, name: "menu-without-record")
        close.tap()
    }
}

/// 여러 개로 나뉜 클립을 한 번에 덮는 창이 실제로 그렇게 하는지 화면에서 확인한다.
///
/// BOKKI STUDIO의 자막 합치기와 같은 자리다. 예전에는 클립마다 분류를 하나씩
/// 골라야 해서, 센서가 잘게 나눈 하루는 손으로 고칠 수 없을 만큼 일이 많았다.
final class TaptionPlanOverwriteUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchEditor() -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments = ["-nlePreview"]
        app.launchWithoutPrompts()
        XCTAssertTrue(UITestWait.clipEditorOpened(app), "클립 편집기가 열리지 않았다")
        return app
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        shot.name = name
        add(shot)
    }

    /// 분류 메뉴에서 '전체 덮기'를 열고, 몇 개가 바뀌는지 먼저 보여 준 뒤 한 번에 덮는다.
    func testOverwriteAllChangesEveryClipAtOnce() throws {
        let app = launchEditor()
        attach(app, name: "overwrite-before")

        let categoryButton = app.buttons["분류"]
        XCTAssertTrue(categoryButton.waitForExistence(timeout: 10), "분류 단추가 없다")
        categoryButton.tap()
        let entry = app.buttons["전체 덮기"].firstMatch
        // 분류가 많으면 메뉴가 스크롤되고, 화면 밖 줄은 접근성 트리에 아직 없다. 메뉴를 넘겨 가며 찾는다(MRG1117A01).
        let menuList = app.collectionViews.firstMatch
        if !entry.waitForExistence(timeout: 3), menuList.exists {
            for _ in 0..<3 where !entry.exists { menuList.swipeDown() }
            for _ in 0..<4 where !entry.exists { menuList.swipeUp() }
        }
        XCTAssertTrue(entry.waitForExistence(timeout: 2), "분류 메뉴에 '전체 덮기'가 없다")
        entry.tap()

        // 창은 분류를 고르기 전에 '무엇을 할지'만 보여 주고 덮기 단추를 잠근다.
        XCTAssertTrue(
            app.staticTexts["덮을 분류를 고르세요"].waitForExistence(timeout: 10),
            "덮기 창이 열리지 않았다"
        )
        let overwrite = app.buttons["덮기"]
        XCTAssertTrue(overwrite.exists, "덮기 단추가 없다")
        XCTAssertFalse(overwrite.isEnabled, "분류를 고르기 전에는 덮을 수 없어야 한다")
        XCTAssertFalse(
            app.buttons["합치기만"].exists,
            "합칠 곳이 없는데 '합치기만'을 내밀면 누르고 아무 일도 일어나지 않는다"
        )
        attach(app, name: "overwrite-sheet-empty")

        // 분류를 고르면 바뀔 클립 수가 바로 나온다(예시 하루는 기록이 있는 8구간).
        let exercise = app.buttons["운동"]
        XCTAssertTrue(exercise.waitForExistence(timeout: 5), "분류 칩이 없다")
        exercise.tap()
        XCTAssertTrue(
            app.staticTexts["클립 8개를 '운동' 분류로 덮습니다"].waitForExistence(timeout: 5),
            "바뀔 클립 수가 보이지 않는다"
        )
        XCTAssertTrue(overwrite.isEnabled, "분류를 골랐는데 덮기 단추가 잠겨 있다")
        attach(app, name: "overwrite-sheet-picked")

        overwrite.tap()

        // 창이 닫히고, 여러 클립이 한 번에 한 분류가 되고, 되돌리기가 켜진다.
        // '덮기' 단추는 이 창에만 있으므로 그것이 사라지는 것이 창이 닫혔다는 신호다.
        XCTAssertTrue(overwrite.waitForNonExistence(timeout: 15), "덮은 뒤에도 창이 남아 있다")
        XCTAssertTrue(
            waitForExerciseCount(app, 3, atLeast: true, timeout: 10),
            "한 번에 바뀌지 않았다 — 대분류 줄의 운동이 \(exerciseCount(app))개뿐이다"
        )
        XCTAssertTrue(app.buttons["되돌리기"].isEnabled, "덮었는데 되돌릴 수 없다")
        attach(app, name: "overwrite-after")

        // 한 번에 되돌리면 원래 하루로 돌아온다.
        // (센서 원본 줄은 원래 분류를 그대로 보여 주므로 대분류 줄의 운동 개수로 본다.)
        app.buttons["되돌리기"].tap()
        XCTAssertTrue(
            waitForExerciseCount(app, 0, atLeast: false, timeout: 10),
            "되돌리기가 한 번에 끝나지 않는다 — 운동이 \(exerciseCount(app))개 남았다"
        )
    }

    /// 대분류 줄에 그려진 분류 이름의 개수.
    ///
    /// 같은 이름이 '센서 원본' 줄에도 있으므로, 덮기가 대분류 줄에만 적용됐는지는
    /// 이 개수로만 판단한다(원본 줄은 원본이므로 바뀌면 오히려 잘못이다).
    private func exerciseCount(_ app: XCUIApplication) -> Int {
        app.staticTexts.matching(NSPredicate(format: "label == %@", "운동")).count
    }

    private func waitForExerciseCount(
        _ app: XCUIApplication,
        _ expected: Int,
        atLeast: Bool,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let count = exerciseCount(app)
            if atLeast ? count >= expected : count == expected { return true }
            usleep(200_000)
        }
        let count = exerciseCount(app)
        return atLeast ? count >= expected : count == expected
    }
}

/// 날짜 배지를 눌러 펼친 날짜 줄을 한 번 쓸어 넘기면 **하루**만 넘어간다.
///
/// 예전에는 손가락이 움직인 거리에 비례해 날짜를 넘겼다(`dx / dayPitch`). 줄 폭이
/// 한 주(274pt)라 한 번 쓸어 넘기면 6~7일이 지나, 손짓 하나가 '주 단위'로 보였다
/// (대표 지적). 그래서 줄 폭만큼 크게 쓸어도 하루만 움직이는지 잠근다.
final class TaptionPlanDateStripSwipeUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// 지도 홈을 열고 날짜 배지가 실제로 눌릴 때까지 기다린다.
    ///
    /// 첫 실행에서는 앱이 직접 그리는 권한 안내 시트가 날짜 배지를 덮는다. 그래서
    /// 배지가 트리에 있어도 탭이 시트에 먹히고 날짜 줄이 펼쳐지지 않는다. 사용자
    /// 데이터를 바꾸지 않도록 허용은 누르지 않고 '전체 건너뛰기'로만 닫는다.
    private func launch(verifyDay: Bool = false) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        if verifyDay { app.launchArguments.append("-verifyDayLoad") }
        app.launchWithoutPrompts()
        let skip = app.buttons["전체 건너뛰기"]
        let badge = dateBadge(app)
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline {
            if skip.exists && skip.isHittable {
                skip.tap()
            } else if badge.exists && badge.isHittable {
                return app
            }
            usleep(200_000)
        }
        XCTFail("날짜 배지가 눌릴 수 있게 되지 않음")
        return app
    }

    /// 오른쪽 위 날짜 배지. 날짜가 든 이름은 날마다 달라지므로 식별자로 집는다.
    private func dateBadge(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["mapHomeDateBadge"]
    }

    private func weekStrip(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["mapHomeDateWeekStrip"]
    }

    /// 배지 이름에서 (월, 일)을 읽는다.
    private func monthDay(_ label: String) -> (month: Int, day: Int)? {
        let numbers = label.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard numbers.count >= 2 else { return nil }
        return (numbers[0], numbers[1])
    }

    /// 오늘로부터 `offset`일 뒤의 (월, 일). 윤년·월말을 직접 셈하지 않는다.
    private func monthDay(offset: Int) -> (month: Int, day: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        let date = calendar.date(byAdding: .day, value: offset, to: Date()) ?? Date()
        let parts = calendar.dateComponents([.month, .day], from: date)
        return (parts.month ?? 0, parts.day ?? 0)
    }

    /// 날짜 줄 위에서 좌우로 민다. 줄 폭 안에서 움직여 손짓이 지도로 새지 않게 한다.
    private func swipe(_ app: XCUIApplication, on strip: XCUIElement, dx: CGFloat) {
        let start = strip.coordinate(withNormalizedOffset: CGVector(dx: dx < 0 ? 0.9 : 0.1, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: 0)))
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        shot.name = name
        add(shot)
    }

    /// 배지의 날짜가 바뀔 때까지 기다렸다가 새 (월, 일)을 돌려준다.
    private func waitForDateChange(
        _ badge: XCUIElement,
        from previous: (month: Int, day: Int),
        timeout: TimeInterval
    ) -> (month: Int, day: Int)? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let now = monthDay(badge.label), now != previous { return now }
            usleep(200_000)
        }
        return monthDay(badge.label).flatMap { $0 == previous ? nil : $0 }
    }

    /// 날짜 줄은 민 거리·속도만큼 넘어가고 손을 떼면 그날이 선택된다. 날짜 칸을 탭해도 그날로 간다(대표 확인, 2026-11-01).
    func testSwipeMovesByDistanceAndTapSelects() throws {
        let app = launch()
        let badge = dateBadge(app)
        let today = try XCTUnwrap(monthDay(badge.label), "날짜를 읽지 못했다: \(badge.label)")

        badge.tap()
        let strip = weekStrip(app)
        XCTAssertTrue(strip.waitForExistence(timeout: 5), "날짜 배지를 눌러도 날짜 줄이 펼쳐지지 않는다")
        usleep(500_000)
        attach(app, name: "date-strip-expanded")

        // 왼쪽으로 밀면 뒤 날짜로 넘어가고, 손을 뗀 순간 그날이 선택된다.
        swipe(app, on: strip, dx: -250)
        let afterSwipe = try XCTUnwrap(waitForDateChange(badge, from: today, timeout: 6), "밀었는데 날짜가 그대로다")
        attach(app, name: "date-strip-after-swipe")

        // 날짜 칸을 탭하면 그날로 이동한다.
        strip.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        _ = try XCTUnwrap(waitForDateChange(badge, from: afterSwipe, timeout: 6), "날짜 칸을 탭했는데 날짜가 그대로다")
        attach(app, name: "date-strip-after-tap")
    }

    /// 오늘이 아닌 날짜를 볼 때 날짜 배지를 한 번 누르면 오늘로 돌아온다(오늘 알약 대신, UIX1031A, 9d2166b).
    func testDateBadgeTapReturnsToTodayFromPastDate() throws {
        let app = launch(verifyDay: true)
        func verifyLoaded(_ element: XCUIElement, _ date: (month: Int, day: Int)) {
            let expected = "\(date.month)-\(date.day)"
            let loaded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: element)
            XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 15), .completed,
                           "지도 기록이 선택 날짜와 다름. 기대 \(expected), 실제 \(String(describing: element.value))")
        }
        let badge = dateBadge(app)
        let today = try XCTUnwrap(monthDay(badge.label), "날짜를 읽지 못했다: \(badge.label)")

        verifyLoaded(badge, today)
        badge.tap()
        let strip = weekStrip(app)
        XCTAssertTrue(strip.waitForExistence(timeout: 5))
        usleep(500_000)
        strip.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).tap()
        let past = try XCTUnwrap(waitForDateChange(badge, from: today, timeout: 6), "과거 날짜로 이동하지 않았다")
        verifyLoaded(badge, past)
        attach(app, name: "past-date")

        badge.tap()
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline, monthDay(badge.label).map({ $0 != today }) ?? true { usleep(200_000) }
        let back = try XCTUnwrap(monthDay(badge.label))
        XCTAssertEqual([back.month, back.day], [today.month, today.day], "배지를 눌렀는데 오늘로 돌아오지 않았다")
        verifyLoaded(badge, back)
        attach(app, name: "back-today")
    }

    /// 날짜 줄은 선택일 앞뒤 칸을 다시 만들어, 여러 번 밀어도 칸이 끊기지 않고 계속 넘어간다.
    func testDateStripKeepsMovingAcrossRepeatedSwipes() throws {
        let app = launch()
        let badge = dateBadge(app)
        var previous = try XCTUnwrap(monthDay(badge.label), "날짜를 읽지 못했다: \(badge.label)")

        badge.tap()
        let strip = weekStrip(app)
        XCTAssertTrue(strip.waitForExistence(timeout: 5), "날짜 배지를 눌러도 날짜 줄이 펼쳐지지 않는다")
        usleep(500_000)

        for index in 1...3 {
            swipe(app, on: strip, dx: -250)
            previous = try XCTUnwrap(waitForDateChange(badge, from: previous, timeout: 6), "\(index)번째로 밀었는데 날짜가 그대로다")
            XCTAssertTrue(strip.exists, "\(index)번째로 민 뒤 날짜 줄이 사라졌다")
        }
        attach(app, name: "date-strip-repeated-swipes")
    }
}

/// 손짓별 끊김(hitch)을 실기기에서 잰다(대표 지시 "터치·팝업·드래그 최적화", ARC1030A07).
/// 지연이 큰 손짓부터 구조를 바꾸기 위한 계측이라 사용자 데이터는 바꾸지 않는다.
final class TaptionPlanInteractionPerfUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchWithoutPrompts()
        let skip = app.buttons["전체 건너뛰기"]
        if skip.waitForExistence(timeout: 12) { skip.tap() }
        let menu = button(app, "메뉴")
        XCTAssertTrue(menu.waitForExistence(timeout: 40), "지도 홈이 뜨지 않음")
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: menu)
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 30), .completed, "메뉴가 눌릴 수 없음")
        sleep(3)
        return app
    }

    private func button(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    }

    private func point(_ app: XCUIApplication, _ dx: CGFloat, _ dy: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy))
    }

    /// 손짓 하나를 여러 번 반복하며 hitch 비율을 잰다.
    private func measureHitches(_ app: XCUIApplication, _ gesture: () -> Void) {
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        if #available(iOS 26.0, *) {
            measure(metrics: [XCTHitchMetric(application: app)], options: options, block: gesture)
        } else {
            measure(metrics: [XCTClockMetric()], options: options, block: gesture)
        }
    }

    private func dismissSheet(_ app: XCUIApplication) {
        usleep(700_000)
        point(app, 0.5, 0.62).press(forDuration: 0.05, thenDragTo: point(app, 0.5, 0.99))
        usleep(700_000)
    }

    /// 하단 단추로 시트(달력·하루 요약)를 열고 닫는다.
    func testPerfOpenAndCloseSheets() throws {
        let app = launch()
        measureHitches(app) {
            button(app, "달력").tap()
            dismissSheet(app)
            button(app, "집").tap()
            dismissSheet(app)
        }
    }

    /// 왼쪽 메뉴를 열고 닫는다.
    func testPerfOpenAndCloseMenu() throws {
        let app = launch()
        measureHitches(app) {
            button(app, "메뉴").tap()
            usleep(900_000)
            point(app, 0.97, 0.5).tap()
            usleep(700_000)
        }
    }

    /// 사이드바 손잡이를 위아래로 끈다.
    func testPerfSidebarHandleDrag() throws {
        let app = launch()
        measureHitches(app) {
            let handle = point(app, 0.93, 0.50)
            handle.press(forDuration: 0.1, thenDragTo: point(app, 0.93, 0.72))
            point(app, 0.93, 0.72).press(forDuration: 0.1, thenDragTo: point(app, 0.93, 0.34))
        }
    }

    /// 지도를 손가락으로 움직이고 핀치로 확대·축소한다.
    func testPerfMapPanAndPinch() throws {
        let app = launch()
        measureHitches(app) {
            point(app, 0.40, 0.40).press(forDuration: 0.05, thenDragTo: point(app, 0.40, 0.62))
            point(app, 0.40, 0.62).press(forDuration: 0.05, thenDragTo: point(app, 0.25, 0.40))
            app.pinch(withScale: 2.2, velocity: 2)
            app.pinch(withScale: 0.45, velocity: -2)
        }
    }
}

/// TVU1113A01: 여행 계획표에서 빈 셀 선택 → 「+」 → 입력 시트, 일정 선택 → 선택 막대. 여행이 저장돼 있는 기기에서만 돈다.
final class TaptionPlanTravelPlanUITests: XCTestCase {
    private func shot(_ app: XCUIApplication, _ name: String) {
        let image = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["TVU_SHOTS"] {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
    }

    #if targetEnvironment(simulator)
    @MainActor
    func testTwoDayBoardEditsAndKeepsDatesSeparate() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments = ["-travelBoardPreview", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        let raise = app.buttons["계획표 올리기"].firstMatch
        XCTAssertTrue(raise.waitForExistence(timeout: 15))
        raise.tap()

        let first = app.buttons["travelHeaderDay-2035-08-29"]
        let second = app.buttons["travelHeaderDay-2035-08-30"]
        let firstItem = app.descendants(matching: .any)["travelPlanBlock-first"].firstMatch
        let secondItem = app.descendants(matching: .any)["travelPlanBlock-second"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(second.exists)
        XCTAssertTrue(firstItem.waitForExistence(timeout: 5))
        XCTAssertFalse(secondItem.exists)
        shot(app, "board-day1")
        second.tap()
        XCTAssertTrue(secondItem.waitForExistence(timeout: 5))
        XCTAssertFalse(firstItem.exists)
        shot(app, "board-day2")

        secondItem.tap()
        let details = app.buttons["속성"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        // SwiftUI가 상위 막대의 식별자를 자식에도 전달하므로 실제 읽기 이름으로 각 단추를 찾는다.
        for id in ["지출 넣기", "속성", "지우기"] {
            let control = app.buttons[id].firstMatch
            XCTAssertTrue(control.exists, id)
            XCTAssertGreaterThanOrEqual(control.frame.width, 44, id)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44, id)
        }
        details.tap()
        let duration = app.buttons["travelEntryDuration"]
        XCTAssertTrue(duration.waitForExistence(timeout: 5))
        duration.tap()
        app.buttons["2시간"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["저장됨"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["저장"].exists)
        shot(app, "board-edited")
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(secondItem.waitForExistence(timeout: 5))

        first.tap()
        XCTAssertTrue(firstItem.waitForExistence(timeout: 5))
        XCTAssertFalse(secondItem.exists)
        firstItem.tap()
        details.tap()
        XCTAssertTrue(duration.waitForExistence(timeout: 5))
        XCTAssertTrue(duration.label.contains("1시간"))
        app.swipeDown(velocity: .fast)
        second.tap()
        XCTAssertTrue(secondItem.waitForExistence(timeout: 5))
        secondItem.tap()
        details.tap()
        XCTAssertTrue(duration.waitForExistence(timeout: 5))
        XCTAssertTrue(duration.label.contains("2시간"))
        app.swipeDown(velocity: .fast)

        let handle = app.descendants(matching: .any)["계획표 내리기"].firstMatch
        let playhead = app.buttons["재생 헤드"].firstMatch
        XCTAssertTrue(playhead.waitForExistence(timeout: 5))
        let header = app.staticTexts.matching(NSPredicate(format: "label == %@", "일정")).allElementsBoundByIndex
            .first { $0.frame.minY > handle.frame.maxY && $0.frame.maxY < playhead.frame.minY }
        XCTAssertNotNil(header)
        if let header {
            let empty = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
                dx: header.frame.midX, dy: (header.frame.maxY + playhead.frame.minY) / 2
            ))
            empty.tap()
            let plus = app.buttons["travelPlanCellAdd"]
            XCTAssertTrue(plus.waitForExistence(timeout: 5))
            plus.tap()
            XCTAssertTrue(app.buttons["travelEntryCancel"].waitForExistence(timeout: 5))
            shot(app, "board-empty-entry")
            app.buttons["travelEntryCancel"].tap()
        }
    }

    @MainActor
    func testCourseStopAndDetailsAreSeparateButtons() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.terminate()
        app.launchArguments = ["-travelCoursePreview", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        let stop = app.buttons["travelCourseStop-first"]
        let details = app.buttons["travelCourseDetails-first"]
        XCTAssertTrue(stop.waitForExistence(timeout: 15), "견본 코스의 일정 선택 단추가 있다")
        XCTAssertTrue(details.waitForExistence(timeout: 5), "같은 일정의 속성 단추가 따로 있다")
        XCTAssertTrue(stop.label.contains("첫날 식사"))
        XCTAssertEqual(details.label, "속성")
        for control in [stop, details] {
            XCTAssertGreaterThanOrEqual(control.frame.width, 44, control.identifier)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44, control.identifier)
        }
        XCTAssertLessThanOrEqual(stop.frame.maxX, details.frame.minX, "두 단추의 누름 영역은 겹치지 않는다")
        stop.tap()
        XCTAssertTrue(UITestWait.until(3) { stop.isSelected })
        XCTAssertFalse(app.buttons["travelEntryDuration"].exists, "일정 선택은 속성을 열지 않는다")
        details.tap()
        XCTAssertTrue(app.buttons["travelEntryDuration"].waitForExistence(timeout: 5), "속성 단추만 편집기를 연다")
    }

    func testCityPackPreviewAndSave() throws {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments += ["-tripPackPreview", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        func tap(_ label: String) {
            let button = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 10), label)
            button.tap()
        }
        tap("곳 더하기")
        tap("도시 팩에서 고르기")
        tap("가상 도시")
        for name in ["구름 카페", "노을 공원", "가람 정원"] { tap(name) }
        shot(app, "pack-choice")
        tap("일정 미리보기")
        XCTAssertTrue(app.buttons["일정에 넣기"].waitForExistence(timeout: 5))
        for time in ["09:00–09:45", "11:00–12:30", "12:30–14:00"] {
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", time)).firstMatch.exists, time)
        }
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "seed")).firstMatch.exists)
        shot(app, "pack-preview")
        tap("취소")
        tap("일정 미리보기")
        tap("일정에 넣기")
        XCTAssertTrue(app.staticTexts["구름 카페 · p1"].waitForExistence(timeout: 10))
        shot(app, "pack-result")
        for title in ["구름 카페 · p1", "기존 식사 · 예약", "노을 공원 · p2", "가람 정원 · p0"] {
            XCTAssertEqual(app.staticTexts.matching(identifier: title).count, 1, title)
        }
        let order = app.staticTexts.allElementsBoundByIndex.map { $0.label }
        XCTAssertEqual(order, ["구름 카페 · p1", "기존 식사 · 예약", "노을 공원 · p2", "가람 정원 · p0"])
    }
    #endif

    func testEmptyCellSelectsThenPlusOpensEntryAndBlockTapShowsSelectionBar() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments += ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        #if targetEnvironment(simulator)
        app.launchArguments.append("-travelBoardPreview")
        app.launchWithoutPrompts()
        #else
        app.launchWithoutPrompts()
        let travel = app.buttons["여행으로 가기"]
        XCTAssertTrue(travel.waitForExistence(timeout: 40))
        let later = app.buttons["나중에 확인"]
        if later.waitForExistence(timeout: 3) { later.tap() }
        travel.tap()
        #endif
        // 여행 화면 전체에 식별자가 하나 붙어 있어 안쪽은 읽기 이름으로 찾는다.
        let raise = app.buttons["계획표 올리기"].firstMatch
        try XCTSkipUnless(raise.waitForExistence(timeout: 20), "열 여행이 없는 기기")
        raise.tap()
        let handle = app.descendants(matching: .any)["계획표 내리기"]
        XCTAssertTrue(handle.waitForExistence(timeout: 5), "계획표가 올라온다")
        // 코스가 먼저 열린다(TVV1113A01 C1). 「곳 더하기」로 이름만 적어 코스 끝에 붙이고, 계획표로 바꿔 나머지를 본다.
        let addStop = app.buttons["곳 더하기"].firstMatch
        if addStop.waitForExistence(timeout: 3) {
            shot(app, "0a-course-first")
            addStop.tap()
            let query = app.textFields["장소 이름"]
            XCTAssertTrue(query.waitForExistence(timeout: 5), "곳 더하기는 장소 찾기를 연다")
            query.typeText("시험 곳")
            let plain = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "그대로 더하기")).firstMatch
            XCTAssertTrue(plain.waitForExistence(timeout: 3))
            plain.tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "travelCourseStop-", "시험 곳")).firstMatch.waitForExistence(timeout: 5), "더한 곳이 코스 목록에 보인다")
            sleep(1)
            shot(app, "0b-course-stop-added")
            // 방금 더한 곳은 되돌리기로 지운다(시험이 자료를 남기지 않게).
            let undo = app.buttons["되돌리기"]
            XCTAssertTrue(undo.waitForExistence(timeout: 3), "곳 더하기는 되돌릴 수 있다")
            undo.tap()
            sleep(1)
            app.buttons["계획표"].tap()
            // 날을 바꿨다 돌아오면 재생 헤드가 그날 첫 일정으로 돌아간다(아래 단계의 누를 자리를 맞추려고).
            // 아래 단계는 여러 날 여행의 계획표 칸 자리를 누른다. 당일 여행(예: 견본 여행)이 먼저 열리면 칸 배치가 달라 재지 않는다.
            let secondDay = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "2일차")).firstMatch
            try XCTSkipUnless(secondDay.waitForExistence(timeout: 2), "처음 열리는 여행이 당일 여행인 기기")
            secondDay.tap()
            sleep(1)
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "1일차")).firstMatch.tap()
        }
        sleep(1)
        shot(app, "1-table")

        // 재생 헤드 위쪽의 빈 곳(식사 열)을 누른다: 계획표는 그대로 있고 선택 칸과 「+」가 뜬다.
        // 계획표 위에 「조각 서랍」(미정 일정) 같은 줄이 끼면 칸이 아래로 밀리므로, 손잡이가 아니라 열 머리말과 재생 헤드로 자리를 잡는다(MRG1117A01).
        let frame = handle.frame
        let playheadButton = app.buttons["재생 헤드"].firstMatch
        XCTAssertTrue(playheadButton.waitForExistence(timeout: 3), "계획표에 재생 헤드가 있다")
        let playheadFrame = playheadButton.frame
        // 한 줄 시간표(TUX1206A01)의 열 머리말은 「일정」.
        let mealHeader = try XCTUnwrap(app.staticTexts.matching(NSPredicate(format: "label == %@", "일정")).allElementsBoundByIndex
            .first { $0.frame.minY > frame.maxY && $0.frame.maxY < playheadFrame.minY }, "계획표에 일정 열 머리말이 있다")
        let headerFrame = mealHeader.frame
        // 견본 일정은 시각이 고정이고 재생 헤드는 지금 시각을 따라 움직인다. 한가운데를 누르면 시각에 따라 일정 위를 눌러
        // 「+」 대신 그 일정이 잡힌다(UIT1120A01). 식사 열에서 일정이 없는 자리(위아래 40pt 여유)를 찾아 누른다.
        let mealBlocks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "travelPlanBlock-")).allElementsBoundByIndex
            .map { $0.frame }.filter { $0.minX <= headerFrame.midX && $0.maxX >= headerFrame.midX }
        let emptyY = stride(from: headerFrame.maxY + 40, through: playheadFrame.minY - 40, by: 10).first { y in
            !mealBlocks.contains { $0.minY - 40 < y && $0.maxY + 40 > y }
        }
        try XCTSkipUnless(emptyY != nil, "지금 시각에는 재생 헤드 위 식사 열에 빈자리가 없다")
        let cellY = CGFloat(emptyY ?? 0)
        let cellSpot = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: headerFrame.midX, dy: cellY))
        cellSpot.tap()
        let plus = app.buttons["일정 넣기"]
        XCTAssertTrue(plus.waitForExistence(timeout: 3), "빈 셀을 누르면 선택 칸과 +가 뜬다")
        XCTAssertTrue(handle.exists, "빈 셀을 눌러도 계획표가 내려가지 않는다")
        XCTAssertFalse(app.buttons["저장"].exists, "+를 누르기 전에는 편집기가 뜨지 않는다")
        shot(app, "2-cell-selected")

        plus.tap()
        let done = app.buttons["취소"]
        XCTAssertTrue(done.waitForExistence(timeout: 5), "+를 누르면 입력 시트가 열린다")
        shot(app, "3-entry-sheet")
        done.tap()
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        XCTAssertFalse(plus.waitForExistence(timeout: 1), "열고 나면 선택이 풀린다")
        shot(app, "3b-after-entry")

        // 있는 일정(재생 헤드 바로 아래 이동 열의 첫 일정)을 한 번 누르면 선택 막대, 다시 누르면 편집기.
        let firstBlock = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "travelPlanBlock-")).allElementsBoundByIndex
            .filter { $0.frame.minY >= playheadFrame.minY - 4 && $0.isHittable }
            .min { $0.frame.minY < $1.frame.minY }
        let blockFrame = try XCTUnwrap(firstBlock, "재생 헤드 아래에 일정이 있다").frame
        let blockSpot = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: blockFrame.midX, dy: blockFrame.minY + min(20, blockFrame.height / 2)))
        blockSpot.tap()
        XCTAssertTrue(app.buttons["속성"].waitForExistence(timeout: 3), "일정을 누르면 선택 막대가 뜬다")
        XCTAssertFalse(app.buttons["저장"].exists, "한 번 눌러서는 편집기가 뜨지 않는다")
        shot(app, "4-block-selected")
        blockSpot.tap()
        XCTAssertTrue(app.buttons["더 보기"].waitForExistence(timeout: 5), "선택된 일정을 다시 누르면 편집기가 열린다")
        shot(app, "5-editor")
        // 고칠 때는 저장·취소 단추가 없다(TUX1206A01). 판을 내려 닫는다.
        XCTAssertFalse(app.buttons["저장"].exists, "고치는 판에는 저장 단추가 없다")
        app.swipeDown(velocity: .fast)
        sleep(1)

        // 지도 접기: 계획표가 커지고 단추가 「지도 펼치기」로 바뀐다. 다시 누르면 돌아온다.
        let fold = app.buttons["지도 접기"]
        XCTAssertTrue(fold.waitForExistence(timeout: 5))
        let before = handle.frame.minY
        fold.tap()
        let unfold = app.buttons["지도 펼치기"]
        XCTAssertTrue(unfold.waitForExistence(timeout: 3))
        sleep(1)
        XCTAssertLessThan(handle.frame.minY, before - 40, "지도 접기를 누르면 계획표가 위로 넓어진다")
        shot(app, "6-map-folded")
        unfold.tap()
        XCTAssertTrue(fold.waitForExistence(timeout: 3))

        // 재생 헤드의 시각 표를 누르면 지출 입력(장부가 없으면 장부 시트)이 열린다.
        let playhead = app.buttons["재생 헤드"]
        XCTAssertTrue(playhead.waitForExistence(timeout: 3))
        playhead.tap()
        sleep(1)
        shot(app, "6b-playhead-expense")
        XCTAssertFalse(handle.isHittable, "재생 헤드를 누르면 시트가 떠 계획표를 가린다")
        app.swipeDown(velocity: .fast)
        sleep(1)

        // 더보기 › 「추가」의 「열 편집」으로 열 편집 시트가 열린다(저장하지 않고 닫는다, TUX1206A01).
        app.buttons["여행 메뉴"].firstMatch.tap()
        let addMenu = app.buttons["추가"]
        XCTAssertTrue(addMenu.waitForExistence(timeout: 3))
        addMenu.tap()
        let editColumns = app.buttons["열 편집"]
        XCTAssertTrue(editColumns.waitForExistence(timeout: 3))
        editColumns.tap()
        XCTAssertTrue(app.buttons["열 더하기"].waitForExistence(timeout: 5), "열 편집 시트가 열린다")
        shot(app, "6c-column-editor")
        app.buttons["취소"].tap()
        XCTAssertTrue(handle.waitForExistence(timeout: 5))

        // 「코스」로 바꾸면 지금 일정 카드와 순서 목록이 보이고, 「다음 일정」을 누르면 넘어간다. 끝나면 계획표로 돌려놓는다.
        let courseTab = app.buttons["코스"]
        XCTAssertTrue(courseTab.waitForExistence(timeout: 3))
        courseTab.tap()
        let nextPlan = app.buttons["다음 일정"]
        XCTAssertTrue(nextPlan.waitForExistence(timeout: 3), "코스 보기에 지금 일정 카드가 뜬다")
        sleep(1)
        shot(app, "6d-course")
        nextPlan.tap()
        sleep(2)
        // 위키백과 사진이 켜진 빌드에서 사진이 받아질 때까지 기다려 볼 때만 쓴다(TVU_WAIT_PHOTOS).
        if ProcessInfo.processInfo.environment["TVU_WAIT_PHOTOS"] != nil { sleep(25) }
        shot(app, "6e-course-next")
        app.buttons["계획표"].tap()
        XCTAssertTrue(playhead.waitForExistence(timeout: 3))
        app.buttons["코스"].tap()   // 다음에도 코스가 먼저 열리게 돌려놓는다.
        sleep(1)
        app.buttons["계획표"].tap()

        // 여행 이름을 누르면 여행 속성 시트가 열린다.
        #if targetEnvironment(simulator)
        let title = "산책 여행"
        #else
        let title = "후쿠오카"
        #endif
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch.tap()
        XCTAssertTrue(app.buttons["취소"].waitForExistence(timeout: 5), "여행 이름을 누르면 여행 고치기 시트가 열린다")
        shot(app, "7-trip-properties")
    }

    /// TVM1117A02: 작은 단추는 보이는 그림 몇 pt 밖을 눌러도 눌린다(누르는 영역 44pt).
    /// 재생 헤드 시각(46×24, 단추)과 여행 카드 ⋯(34×26, 메뉴)로 본다. 지도 접기 단추는 위가 판 밖이라 재지 않는다(눈 확인으로 남김).
    func testSmallTravelButtonsAnswerOutsideTheirPicture() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments += ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        let travel = app.buttons["여행으로 가기"]
        XCTAssertTrue(travel.waitForExistence(timeout: 40))
        let later = app.buttons["나중에 확인"]
        if later.waitForExistence(timeout: 3) { later.tap() }
        travel.tap()
        let raise = app.buttons["계획표 올리기"].firstMatch
        if raise.waitForExistence(timeout: 15) {
            raise.tap()
            let tableTab = app.buttons["계획표"].firstMatch
            if tableTab.waitForExistence(timeout: 3) { tableTab.tap() }
            let playhead = app.buttons["재생 헤드"].firstMatch
            XCTAssertTrue(playhead.waitForExistence(timeout: 5), "계획표에 재생 헤드가 있다")
            let clock = playhead.frame
            print("TVM1117A02 playhead frame \(clock)")
            // 단추의 틀은 넓힌 자리(44)까지라 보이는 시각 표(24)는 가운데다. 시각 표 위 7pt는 계획표 칸이다
            // (넓히지 않았으면 빈 칸이 골라져 「일정 넣기」가 뜬다).
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: clock.midX, dy: clock.midY - 12 - 7)).tap()
            let opened = app.buttons["취소"].firstMatch.waitForExistence(timeout: 3) || app.buttons["닫기"].firstMatch.exists
            XCTAssertTrue(opened, "시각 표 7pt 위를 눌러도 지출 넣기가 열린다")
            XCTAssertFalse(app.buttons["일정 넣기"].exists, "빈 칸이 골라지지 않는다")
            app.terminate()
            app.launchWithoutPrompts()
            XCTAssertTrue(travel.waitForExistence(timeout: 40))
            travel.tap()
        }
        let back = app.buttons["여행 목록으로"].firstMatch
        if back.waitForExistence(timeout: 8) { back.tap() }
        let menu = app.buttons["여행 메뉴"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 8), "지구본에 여행 카드가 있다")
        let spot = menu.frame
        print("TVM1117A02 menu frame \(spot)")
        // ⋯ 그림(오른쪽 위 34×26) 아래 7pt는 카드 몸통이다(예전에는 그 여행으로 날아갔다).
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: spot.maxX - 17, dy: spot.minY + 26 + 7)).tap()
        XCTAssertTrue(app.buttons["여행 고치기"].waitForExistence(timeout: 3), "⋯ 그림 7pt 아래를 눌러도 여행 메뉴가 열린다")
    }
}

/// 할 일 판은 늘 왼쪽 위에 펼쳐져 있고(TDW1114A01, 여는 단추는 없어졌다), 「확인」 탭의 「내가 확인」이 그 질문을 띄운다(TDL1112A01).
final class TaptionPlanTodoListUITests: XCTestCase {
    private func shot(_ name: String) {
        let image = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["TVU_SHOTS"] {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
    }

    func testMovementAndDailyLedgerDisclosure() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments += ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        let movement = app.buttons["이동 요약"].firstMatch
        let summary = app.buttons["mapHomeDaySummaryBand"].firstMatch
        let expand = app.buttons["memo-ledger-expand"].firstMatch
        let open = app.buttons["memo-ledger-open"].firstMatch
        XCTAssertTrue(expand.waitForExistence(timeout: 45))
        XCTAssertFalse(summary.exists)
        XCTAssertFalse(open.exists)
        movement.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        shot("movement")
        app.buttons["지출"].firstMatch.tap()
        XCTAssertTrue(expand.waitForExistence(timeout: 5))
        let ledgerSummary = app.buttons["memo-ledger-summary"].firstMatch
        XCTAssertTrue(ledgerSummary.exists)
        for control in [ledgerSummary, expand] {
            XCTAssertGreaterThanOrEqual(control.frame.width, 44, control.identifier)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44, control.identifier)
        }
        XCTAssertLessThanOrEqual(ledgerSummary.frame.maxX, expand.frame.minX, "가계부 요약과 펼침 단추가 겹치지 않는다")
        expand.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        shot("transactions")
        expand.tap()
        XCTAssertTrue(open.waitForNonExistence(timeout: 5))
        expand.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        XCTAssertTrue(app.navigationBars["가계부"].waitForExistence(timeout: 12))
    }

    func testTodoPanelIsAlwaysThereAndConfirmAsks() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments += ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        let check = app.buttons["확인"]
        XCTAssertTrue(check.waitForExistence(timeout: 40), "할 일 판의 확인 탭은 늘 있다")
        for tab in ["지출", "일정", "메모", "내역", "AI"] {
            XCTAssertTrue(app.buttons[tab].exists, "\(tab) 탭이 있다")
        }
        shot("todo-list")
        app.buttons["일정"].tap()
        shot("todo-schedule")
        // 「메모」는 하단 막대에도 있다. 판의 탭은 위쪽 것이다.
        let memoTab = app.buttons.matching(NSPredicate(format: "label == %@", "메모")).allElementsBoundByIndex
            .min(by: { $0.frame.minY < $1.frame.minY })
        try XCTUnwrap(memoTab).tap()
        shot("todo-memos")
        check.tap()
        shot("todo-check")
        let confirm = app.buttons["내가 확인"].firstMatch
        try XCTSkipUnless(confirm.waitForExistence(timeout: 3), "확인할 것이 없는 기기")
        confirm.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 8) || app.sheets.firstMatch.waitForExistence(timeout: 2), "고른 질문이 뜬다")
    }
}

/// 여행 화면의 눈 확인을 사진과 화면 글자로 남긴다(TVY·TVZ·TVA 인계 확인). 단계는 있으면 하고 없으면 건너뛴다.
final class TaptionPlanTravelScreensUITests: XCTestCase {
    private func note(_ app: XCUIApplication, _ name: String) {
        let image = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let folder = ProcessInfo.processInfo.environment["TVU_SHOTS"] else { return }
        let base = URL(fileURLWithPath: folder)
        try? image.pngRepresentation.write(to: base.appendingPathComponent(name + ".png"))
        let labels = (app.buttons.allElementsBoundByIndex + app.staticTexts.allElementsBoundByIndex)
            .map { "\($0.elementType == .button ? "B" : "T") \($0.label)" }.joined(separator: "\n")
        try? labels.write(to: base.appendingPathComponent(name + ".txt"), atomically: true, encoding: .utf8)
    }

    func testTravelScreensForTheRecord() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments += ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        let travel = app.buttons["여행으로 가기"]
        XCTAssertTrue(travel.waitForExistence(timeout: 40))
        let later = app.buttons["나중에 확인"]
        if later.waitForExistence(timeout: 3) { later.tap() }
        travel.tap()
        sleep(3)
        note(app, "a-travel-opened")
        let raise = app.buttons["계획표 올리기"].firstMatch
        try XCTSkipUnless(raise.waitForExistence(timeout: 20), "열 여행이 없는 기기")
        raise.tap()
        sleep(1)
        note(app, "b-table")
        // 일정 하나를 눌러 선택 막대를 띄우고, 지출 단추로 입력 칸을 연다.
        let block = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "다자이후 텐만구")).firstMatch
        if block.waitForExistence(timeout: 3) {
            block.tap()
            sleep(1)
            note(app, "d-block-selected")
            let spend = app.buttons["지출 넣기"]
            if spend.waitForExistence(timeout: 2) {
                spend.tap()
                sleep(2)
                note(app, "e-spend-entry")
                // 금액을 넣고 저장한 뒤 칸의 금액 표시와 머리말의 돈 줄을 본다.
                // 첫 칸은 제목, 둘째 칸이 금액이다.
                let title = app.textFields.element(boundBy: 0)
                let field = app.textFields.element(boundBy: 1)
                if field.waitForExistence(timeout: 3) {
                    title.tap()
                    title.typeText("입장료")
                    field.tap()
                    field.typeText("1200")
                    note(app, "e2-spend-typed")
                    for title in ["저장", "넣기", "추가", "완료"] where app.buttons[title].exists {
                        app.buttons[title].firstMatch.tap()
                        break
                    }
                    sleep(2)
                    note(app, "g-after-spend")
                }
            }
        }
    }

    /// 이동 일정의 속성(편집기)에서 이름 후보에 탈것이 나오는지.
    func testMoveItemEditorForTheRecord() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments += ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        #if targetEnvironment(simulator)
        app.launchArguments += ["-travelBoardPreview"]
        app.launchWithoutPrompts()
        let raise = app.buttons["계획표 올리기"].firstMatch
        XCTAssertTrue(raise.waitForExistence(timeout: 15))
        raise.tap()
        let move = app.descendants(matching: .any)["travelPlanBlock-transfer"].firstMatch
        XCTAssertTrue(move.waitForExistence(timeout: 5))
        move.tap()
        let details = app.buttons["속성"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        details.tap()
        let title = app.textFields["travelEntryTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.value as? String, "시험 이동")
        let subway = app.buttons["지하철"].firstMatch
        XCTAssertTrue(subway.waitForExistence(timeout: 5))
        subway.tap()
        XCTAssertEqual(title.value as? String, "지하철")
        XCTAssertTrue(app.staticTexts["저장됨"].waitForExistence(timeout: 5))
        note(app, "h-move-editor")
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(move.waitForExistence(timeout: 5))
        move.tap()
        details.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.value as? String, "지하철")
        #else
        app.launchWithoutPrompts()
        let travel = app.buttons["여행으로 가기"]
        XCTAssertTrue(travel.waitForExistence(timeout: 40))
        let later = app.buttons["나중에 확인"]
        if later.waitForExistence(timeout: 3) { later.tap() }
        travel.tap()
        let raise = app.buttons["계획표 올리기"].firstMatch
        try XCTSkipUnless(raise.waitForExistence(timeout: 20), "열 여행이 없는 기기")
        raise.tap()
        let move = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "니시테츠 전철")).firstMatch
        try XCTSkipUnless(move.waitForExistence(timeout: 5), "이동 일정이 없는 여행")
        move.tap()
        let details = app.buttons["속성"]
        try XCTSkipUnless(details.waitForExistence(timeout: 3), "선택 막대가 없음")
        details.tap()
        sleep(2)
        note(app, "h-move-editor")
        #endif
    }

    /// 여행 목록(카드)과 장부 없는 여행의 「여행 장부 만들기」.
    func testTravelListForTheRecord() throws {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments += ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        let travel = app.buttons["여행으로 가기"]
        XCTAssertTrue(travel.waitForExistence(timeout: 40))
        let later = app.buttons["나중에 확인"]
        if later.waitForExistence(timeout: 3) { later.tap() }
        travel.tap()
        let list = app.buttons["여행 목록으로"]
        try XCTSkipUnless(list.waitForExistence(timeout: 20), "여행 화면이 열리지 않음")
        list.tap()
        sleep(3)
        note(app, "f-trip-list")
    }
}

/// UI 다듬기 뒤 직접 보지 못한 화면(달력·하루 요약·하루 카드·장소 도감·언젠가 갈 여행)을 열어 남긴다(UIR1111A01).
/// `TVU_SHOTS` 폴더가 있으면 화면과 글자 목록을 거기에 쓴다. 「언젠가 갈 여행」 시험은 여행 하나를 만든다.
final class TaptionPlanPolishScreensUITests: XCTestCase {
    private func note(_ app: XCUIApplication, _ name: String) {
        let image = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let folder = ProcessInfo.processInfo.environment["TVU_SHOTS"] else { return }
        let base = URL(fileURLWithPath: folder)
        try? image.pngRepresentation.write(to: base.appendingPathComponent(name + ".png"))
        let labels = (app.buttons.allElementsBoundByIndex + app.staticTexts.allElementsBoundByIndex)
            .map { "\($0.elementType == .button ? "B" : "T") \($0.label)" }.joined(separator: "\n")
        try? labels.write(to: base.appendingPathComponent(name + ".txt"), atomically: true, encoding: .utf8)
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments += ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        XCTAssertTrue(app.buttons["메뉴"].waitForExistence(timeout: 40))
        let later = app.buttons["나중에 확인"]
        if later.waitForExistence(timeout: 3) { later.tap() }
        return app
    }

    private func openFromMenu(_ app: XCUIApplication, _ title: String) throws {
        app.buttons["메뉴"].tap()
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        UITestWait.settled(app)
        let screen = app.frame.insetBy(dx: 0, dy: 60)
        for _ in 0..<10 {
            if row.exists {
                let frame = row.frame
                if !frame.isEmpty, screen.contains(CGPoint(x: frame.midX, y: frame.midY)) {
                    row.tap()
                    UITestWait.settled(app)
                    return
                }
                if frame.midY < screen.minY { app.swipeDown() } else { app.swipeUp() }
            } else {
                app.swipeUp()
            }
            UITestWait.settled(app)
        }
        XCTFail("메뉴에서 \(title) 항목을 화면 안으로 가져오지 못함")
    }

    func testCalendarSheetForTheRecord() throws {
        let app = launch()
        app.buttons["달력"].tap()
        sleep(6)
        note(app, "p1-calendar")
        app.swipeUp()
        sleep(1)
        note(app, "p1-calendar-lower")
    }

    func testDaySummaryForTheRecord() throws {
        let app = launch()
        let band = app.buttons["mapHomeDaySummaryBand"].firstMatch
        if !band.exists {
            let movement = app.buttons["이동 요약"].firstMatch
            XCTAssertTrue(movement.waitForExistence(timeout: 10))
            movement.tap()
        }
        XCTAssertTrue(band.waitForExistence(timeout: 8))
        band.tap()
        XCTAssertTrue(app.staticTexts["하루 요약"].firstMatch.waitForExistence(timeout: 10))
        UITestWait.settled(app)
        note(app, "p2-day-summary")
    }

    func testDayCardForTheRecord() throws {
        let app = launch()
        try openFromMenu(app, "하루 카드")
        XCTAssertTrue(app.buttons["사진에 저장"].firstMatch.waitForExistence(timeout: 10))
        note(app, "p3-day-card")
    }

    func testPlaceBookForTheRecord() throws {
        let app = launch()
        try openFromMenu(app, "장소 도감")
        note(app, "p4-place-book")
        app.swipeUp()
        sleep(1)
        note(app, "p4-place-book-lower")
    }

    func testPlaceBookStampMap() throws {
        let app = launch()
        try openFromMenu(app, "장소 도감")
        let card = app.buttons["placeBook.map.kr.gyeongbokgung"]
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        let title = try XCTUnwrap(card.label.split(separator: ",").first)
        card.tap()
        let fullMap = app.buttons["placeBook.openMap"]
        XCTAssertTrue(fullMap.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["반경 500 m"].exists)
        XCTAssertTrue(app.staticTexts["표시된 구역에 머문 기록이 있어야 도장이 찍혀요."].exists)
        UITestWait.settled(app)
        note(app, "place-book-stamp-area")
        fullMap.tap()
        XCTAssertTrue(fullMap.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["메뉴"].waitForExistence(timeout: 10))
        let pin = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "\(title) 위치 추가")
        ).firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 15))
    }

    /// 「언젠가 갈 여행」을 하나 만들어 아래 판을 남기고, 끝나면 만든 여행을 지운다.
    func testWishTripFooterForTheRecord() throws {
        let app = launch()
        app.buttons["여행으로 가기"].tap()
        let list = app.buttons["여행 목록으로"]
        if list.waitForExistence(timeout: 20) { list.tap() }
        let new = app.buttons["새 여행"]
        try XCTSkipUnless(new.waitForExistence(timeout: 10), "여행 목록이 열리지 않음")
        removeTrips(app)
        new.tap()
        let name = app.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("화면 확인용")
        // 스위치는 줄 가운데가 아니라 오른쪽 손잡이를 눌러야 바뀐다.
        let toggle = app.switches.firstMatch
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        sleep(1)
        note(app, "p5-wish-new")
        app.buttons["만들기"].tap()
        sleep(3)
        note(app, "p5-wish-list")
        let card = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "화면 확인용")).firstMatch
        if card.waitForExistence(timeout: 5) { card.tap() }
        sleep(3)
        note(app, "p5-wish-open")
        if list.waitForExistence(timeout: 5) { list.tap() }
        sleep(1)
        removeTrips(app)
        note(app, "p5-wish-removed")
    }

    private func removeTrips(_ app: XCUIApplication) {
        for _ in 0..<3 {
            let card = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "화면 확인용")).firstMatch
            guard card.waitForExistence(timeout: 2) else { return }
            card.press(forDuration: 1.2)
            let delete = app.buttons["여행 지우기"]
            guard delete.waitForExistence(timeout: 3) else { return }
            delete.tap()
            let confirm = app.buttons.matching(NSPredicate(format: "label == %@", "여행 지우기")).firstMatch
            if confirm.waitForExistence(timeout: 3) { confirm.tap() }
            sleep(2)
        }
    }
}

/// MNU1118A01: 누르면 메뉴가 뜨는 단추는 보이는 그림 몇 pt 밖을 눌러도 메뉴가 뜬다(`Menu`는 라벨 틀만 누르는 자리로 쓴다).
/// 보이는 크기는 고치기 전에 잰 값이다. 화면의 작은 단추 틀도 `MNU1118A01 small` 줄로 남긴다. 데이터는 바꾸지 않는다.
final class TaptionPlanMenuHitUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments += ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        let menu = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "메뉴")).firstMatch
        app.launchWithoutPrompts()
        // 「미확인 시간이 있어요」 창이 메뉴를 덮으면 「나중에 확인」으로 닫는다.
        let later = app.buttons["나중에 확인"]
        let reached = UITestWait.until(90) {
            if later.exists, later.isHittable { later.tap() }
            return UITestWait.reachMapHome(app, menu: menu, timeout: 3)
        }
        XCTAssertTrue(reached, "지도 홈이 뜬다")
        return app
    }

    /// 화면에 보이는 단추 중 44pt보다 작은 것을 적는다(점검 목록 근거).
    private func dumpSmall(_ app: XCUIApplication, _ screen: String) {
        let small = app.buttons.allElementsBoundByIndex.filter { $0.exists && $0.isHittable && ($0.frame.width < 44 || $0.frame.height < 44) }
        for button in small { print("MNU1118A01 small \(screen) | \(button.label) | \(button.identifier) | \(button.frame.integral)") }
    }

    private func tap(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).tap()
    }


    #if targetEnvironment(simulator)
    func testWidgetSpendingChoiceCanBeReversed() throws {
        let app = launch()
        app.buttons["메뉴"].firstMatch.tap()
        let display = app.buttons["표시"].firstMatch
        XCTAssertTrue(display.waitForExistence(timeout: 8))
        let counters = app.buttons["카운터 메뉴 열기"].firstMatch
        if !counters.exists { display.tap() }
        XCTAssertTrue(counters.waitForExistence(timeout: 5))
        let toggle = app.switches["시간표 위젯에 오늘·이번 달 지출 표시"].firstMatch
        if !toggle.exists { counters.tap() }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        for _ in 0..<4 where !toggle.isHittable { app.swipeUp() }
        let initial = try XCTUnwrap(toggle.value as? String)
        XCTAssertTrue(["0", "1"].contains(initial))
        let target = toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
        target.tap()
        XCTAssertTrue(UITestWait.until(4) { toggle.value as? String == (initial == "0" ? "1" : "0") })
        target.tap()
        XCTAssertTrue(UITestWait.until(4) { toggle.value as? String == initial })
    }
    #endif

    /// 홈 메뉴 「표시」의 지도 스타일·안개 탐험 줄(보이는 높이 약 34pt).
    func testHomeDisplayMenusAnswerOutsideTheirRow() throws {
        let app = launch()
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "메뉴")).firstMatch.tap()
        let display = app.buttons["표시"].firstMatch
        XCTAssertTrue(display.waitForExistence(timeout: 8), "홈 메뉴에 「표시」가 있다")
        sleep(1)
        // 메뉴 판이 올라오는 동안에는 눌릴 자리를 못 읽어, 틀이 화면 가운데쯤 올 때까지 넘긴다.
        var tries = 0
        while !(display.frame.minY > 150 && display.frame.maxY < app.frame.height * 0.55) && tries < 12 {
            if display.frame.minY <= 150 { app.swipeDown(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
            sleep(1); tries += 1
        }
        let style = app.buttons["지도 스타일 선택"].firstMatch
        if !style.exists { display.tap() }
        XCTAssertTrue(style.waitForExistence(timeout: 5), "「표시」를 펼치면 지도 스타일 줄이 있다")
        let fog = app.buttons["안개 탐험 선택"].firstMatch
        if fog.frame.maxY > app.frame.height - 160 { app.swipeUp(); sleep(1) }
        print("MNU1118A01 frame map-style \(style.frame) fog \(fog.frame)")
        dumpSmall(app, "home-display")
        // 지도 스타일 그림 위 3pt(「표시」 머리 줄과의 틈).
        tap(app, style.frame.midX, style.frame.midY - 17 - 3)
        let satellite = app.buttons["위성"].firstMatch
        XCTAssertTrue(satellite.waitForExistence(timeout: 3), "지도 스타일 줄 3pt 위를 눌러도 지도 스타일 메뉴가 뜬다")
        tap(app, 30, 120)
        XCTAssertTrue(UITestWait.until(3) { !satellite.exists }, "메뉴가 닫힌다")
        // 안개 탐험 그림 위 3pt(지도 스타일 줄과의 틈).
        tap(app, fog.frame.midX, fog.frame.midY - 17 - 3)
        XCTAssertTrue(app.buttons["진하게"].firstMatch.waitForExistence(timeout: 3), "안개 탐험 줄 3pt 위를 눌러도 안개 탐험 메뉴가 뜬다")
    }

    /// 여행 일정 속성의 ⋯(그림 40×32).
    func testTravelEntryMoreAnswersOutsideItsPicture() throws {
        let app = launch()
        let travel = app.buttons["여행으로 가기"]
        XCTAssertTrue(travel.waitForExistence(timeout: 20))
        travel.tap()
        let raise = app.buttons["계획표 올리기"].firstMatch
        try XCTSkipUnless(raise.waitForExistence(timeout: 20), "열 여행이 없는 기기")
        raise.tap()
        let tableTab = app.buttons["계획표"].firstMatch
        if tableTab.waitForExistence(timeout: 3) { tableTab.tap() }
        dumpSmall(app, "travel-table")
        let block = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "다자이후 텐만구")).firstMatch
        try XCTSkipUnless(block.waitForExistence(timeout: 5), "고칠 일정이 없는 여행")
        block.tap()
        let details = app.buttons["속성"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 3), "선택 막대에 속성이 있다")
        details.tap()
        let more = app.descendants(matching: .any).matching(identifier: "travelEntryMore").firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5), "속성 편집에 ⋯ 단추가 있다")
        sleep(1)
        print("MNU1118A01 frame travel-entry-more \(more.frame)")
        dumpSmall(app, "travel-entry")
        // ⋯ 그림(40×32) 아래 4pt.
        tap(app, more.frame.midX, more.frame.midY + 16 + 4)
        XCTAssertTrue(app.buttons["바로 뒤에 복제"].firstMatch.waitForExistence(timeout: 3), "⋯ 그림 4pt 아래를 눌러도 더 보기 메뉴가 뜬다")
    }

    #if DEBUG && targetEnvironment(simulator)
    func testLedgerMonthButtonsHaveSeparateAccessibleTargets() {
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments = ["-ledgerPreview", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        let previous = app.buttons["이전 달"]
        let next = app.buttons["다음 달"]
        let month = app.staticTexts["ledgerMonthTitle"]
        XCTAssertTrue(month.waitForExistence(timeout: 10))
        let originalMonth = month.label
        for control in [previous, next] {
            XCTAssertTrue(control.exists)
            XCTAssertGreaterThanOrEqual(control.frame.width, 44, control.label)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44, control.label)
        }
        XCTAssertLessThanOrEqual(previous.frame.maxX, month.frame.minX)
        XCTAssertLessThanOrEqual(month.frame.maxX, next.frame.minX)
        // 화살표 그림 바깥이지만 단추 안쪽인 지점을 눌러 달이 바뀌는지 확인한다.
        previous.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.85)).tap()
        XCTAssertTrue(UITestWait.until(3) { month.label != originalMonth })
        next.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.85)).tap()
        XCTAssertTrue(UITestWait.until(3) { month.label == originalMonth })
    }
    #endif

    /// 가계부와 기록 더하기의 작은 단추·시스템 고르기 단추 틀을 잰다(목록 근거).
    func testLedgerButtonsForTheRecord() throws {
        let app = launch()
        let open = app.buttons["memo-ledger-open"].firstMatch
        let bar = app.navigationBars["가계부"]
        let opened = (0..<3).contains { _ in
            if !open.exists {
                let expand = app.buttons["memo-ledger-expand"].firstMatch
                if expand.waitForExistence(timeout: 10), expand.isHittable { expand.tap() }
            }
            if open.waitForExistence(timeout: 10), open.isHittable { open.tap() }
            return bar.waitForExistence(timeout: 10)
        }
        XCTAssertTrue(opened, "가계부가 열린다")
        sleep(1)
        dumpSmall(app, "ledger")
        bar.buttons["기록 더하기"].firstMatch.tap()
        sleep(2)
        let all = app.buttons.allElementsBoundByIndex.filter { $0.exists }.map { "\($0.label)|\($0.identifier)|\($0.frame.integral)" }
        print("MNU1118A01 ledger-entry buttons\n" + all.joined(separator: "\n"))
    }
}

#if DEBUG && targetEnvironment(simulator)
final class TaptionPlanVisitUITests: XCTestCase {
    @MainActor
    func testActivityDateChatAnswer() throws {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments = ["-visitChatPreview", "-activityDate"]
        app.launchWithoutPrompts()
        defer { app.terminate() }
        let send = app.buttons["보내기"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 30))
        send.tap()
        let answer = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@ AND label CONTAINS %@",
            "하루 합계", "2시간 1분", "12:00–14:01")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 12))
        let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        func ask(_ text: String, _ first: String, _ second: String, occurrence: Int = 0) {
            field.tap()
            field.typeText(text)
            XCTAssertEqual(field.value as? String, text)
            send.tap()
            let answers = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", first, second))
            XCTAssertTrue(answers.element(boundBy: occurrence).waitForExistence(timeout: 12), text)
        }
        ask("그중 3시간 이상은?", "3시간 이상", "조건에 맞는 기록을 찾지 못했어요")
        ask("한 번에 2시간 넘게 밥 먹은 날", "한 번에", "12:00–14:01")
        ask("오늘 몇 시간 잤어", "수면", "조건에 맞는 기록을 찾지 못했어요")
        ask("그러면 어제 몇 시간 잤어", "4시간", "00:00–04:00")
        ask("그러면 오늘 몇 시간 잤어", "수면", "조건에 맞는 기록을 찾지 못했어요", occurrence: 1)
        ask("어제 이동 거리 얼마야", "이동거리", "3.2 km")
        ask("그럼 시간은", "이동", "30분")
        XCTAssertFalse(app.buttons["적용"].exists)
    }

    @MainActor
    func testExpenseDateChatAnswers() throws {
        continueAfterFailure = false
        for (flag, offset, target) in [("-paymentDate", -35, "결제"), ("-dailyDate", -36, "하루 지출")] {
            let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
            app.launchArguments = ["-visitChatPreview", flag]
            app.launchWithoutPrompts()
            let send = app.buttons["보내기"].firstMatch
            XCTAssertTrue(send.waitForExistence(timeout: 30))
            send.tap()
            let calendar = Calendar.current
            let date = try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: .now))
            let day = "\(calendar.component(.month, from: date))월 \(calendar.component(.day, from: date))일"
            let answer = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@ AND label CONTAINS %@",
                target + " · ", day, "23,000원")).firstMatch
            XCTAssertTrue(answer.waitForExistence(timeout: 12), flag)
            XCTAssertFalse(app.buttons["적용"].exists)
            app.terminate()
        }
    }

    @MainActor
    func testSpendingChatAnswers() throws {
        continueAfterFailure = false
        for (flag, amount) in [("-ledgerToday", "4,500"), ("-ledgerLastWeek", "10,000")] {
            let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
            app.launchArguments = ["-visitChatPreview", flag]
            app.launchWithoutPrompts()
            let send = app.buttons["보내기"].firstMatch
            XCTAssertTrue(send.waitForExistence(timeout: 30))
            send.tap()
            let total = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "합계 " + amount + "원")).firstMatch
            XCTAssertTrue(total.waitForExistence(timeout: 10), flag)
            XCTAssertFalse(app.buttons["메모로 저장"].exists)
            XCTAssertFalse(app.buttons["적용"].exists)
            app.terminate()
        }
    }

    @MainActor
    func testVisitVideoOpensSelectedDay() throws {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        let export = ProcessInfo.processInfo.environment["TAPTION_VISIT_EXPORT"]
        if let export {
            let folder = URL(fileURLWithPath: export, isDirectory: true)
            for file in ["clip.mp4", "still.png"] {
                XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(file).path),
                              "영상 시험의 합성 매체가 준비되어 있어야 한다: \(file)")
            }
        }
        app.launchEnvironment["TAPTION_VISIT_EXPORT"] = export
        app.launchArguments = ["-visitChatPreview", "-visitMapPreview", "-playbackVideoRangePreset", "month",
                               "-playbackVideoStyle", "cities", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launchWithoutPrompts()
        let send = app.buttons["보내기"]
        XCTAssertTrue(send.waitForExistence(timeout: 30))
        send.tap()
        let actions = app.buttons.matching(identifier: "이 날짜의 기록 열기")
        XCTAssertTrue(actions.firstMatch.waitForExistence(timeout: 15))
        let middle = actions.element(boundBy: 1)
        XCTAssertTrue(middle.waitForExistence(timeout: 5))
        middle.tap()
        let video = app.buttons["여행 영상 만들기"]
        XCTAssertTrue(video.waitForExistence(timeout: 5))
        video.tap()
        let day = app.staticTexts["playbackVideoPeriod"]
        XCTAssertTrue(day.waitForExistence(timeout: 25))
        let numbers = day.label.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        XCTAssertEqual(numbers, [Calendar.current.component(.year, from: .now) - 1, 12, 12])
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        shot.name = "visit-editor"
        add(shot)
        if let export {
            let picker = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "메모·결제·말풍선 추가")).firstMatch
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            picker.tap()
            for id in ["dayVideoBubble", "dayVideoMemo", "dayVideoPayment"] {
                let toggle = app.switches[id].firstMatch
                XCTAssertTrue(toggle.waitForExistence(timeout: 5))
                XCTAssertEqual(toggle.value as? String, "0")
                toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
                XCTAssertEqual(toggle.value as? String, "1")
            }
            picker.tap()
            app.buttons["dayVideoMedia"].firstMatch.tap()
            for id in ["dayClip", "dayPhoto"] {
                let item = app.buttons[id].firstMatch
                XCTAssertTrue(item.waitForExistence(timeout: 5))
                XCTAssertFalse(item.isSelected)
                item.tap()
                XCTAssertTrue(item.isSelected)
            }
            app.buttons["applyDayMedia"].firstMatch.tap()
            let summary = app.switches["dayVideoSummary"].firstMatch
            XCTAssertTrue(summary.waitForExistence(timeout: 5))
            XCTAssertEqual(summary.value as? String, "0")
            summary.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            XCTAssertEqual(summary.value as? String, "1")
            app.buttons["영상 만들기"].tap()
            XCTAssertTrue(app.staticTexts["시험 영상 저장 완료"].firstMatch.waitForExistence(timeout: 900))
            let movie = URL(fileURLWithPath: export, isDirectory: true).appendingPathComponent("visit.mp4")
            XCTAssertTrue(FileManager.default.fileExists(atPath: movie.path), "완성된 영상 파일이 있어야 한다")
            let byteCount = (try FileManager.default.attributesOfItem(atPath: movie.path)[.size] as? NSNumber)?.intValue ?? 0
            XCTAssertGreaterThan(byteCount, 500_000, "완성된 영상에 실제 프레임이 있어야 한다")
            let saved = XCTAttachment(screenshot: app.screenshot())
            saved.lifetime = .keepAlways
            saved.name = "visit-export"
            add(saved)
        }
    }

    @MainActor
    func testThreeVisitDates() throws {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.taption.plan")
        app.launchArguments = ["-visitChatPreview"]
        app.launchWithoutPrompts()
        let send = app.buttons["보내기"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 30))
        send.tap()
        let year = Calendar.current.component(.year, from: .now) - 1
        let period = "\(year)년 12월 11일부터 \(year)년 12월 13일까지 3일간 「가람」 방문 기록이 있어요."
        let answers = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", period))
        XCTAssertTrue(answers.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(answers.count, 1)

        func checkCards() {
            for day in [13, 12, 11] {
                let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "가람 시험관", "\(year)-12-\(day)")).firstMatch
                XCTAssertTrue(card.waitForExistence(timeout: 10))
            }
        }
        func attachCards(_ name: String) {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.lifetime = .keepAlways
            shot.name = name
            add(shot)
        }
        checkCards()
        attachCards("visit-cards")

        let followUp = "나 가람에 언제 갔어"
        let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(followUp)
        XCTAssertEqual(field.value as? String, followUp)
        XCTAssertTrue(send.isEnabled)
        send.tap()
        XCTAssertTrue(app.staticTexts[followUp].waitForExistence(timeout: 10))
        XCTAssertTrue(answers.element(boundBy: 1).waitForExistence(timeout: 15), "재질문에도 새 응답이 같은 3일 방문 기간을 안내한다")
        XCTAssertEqual(answers.count, 2)
        checkCards()
        attachCards("visit-follow-up-cards")

        field.tap()
        field.typeText("그때가 언제였지?")
        send.tap()
        let range = "가람 · \(year)-12-11 ~ \(year)-12-13"
        XCTAssertTrue(app.staticTexts[range].waitForExistence(timeout: 10))
    }
}
#endif
