import XCTest

final class BudgetUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String]) {
        app.launchArguments = ["-uitest", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"] + extra
        app.launch()
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func tab(_ name: String) { app.tabBars.buttons[name].tap() }

    private func label(_ id: String) -> String {
        let element = app.staticTexts[id]
        XCTAssertTrue(element.waitForExistence(timeout: 10), id)
        return element.label
    }

    /// 앱이 켜진 뒤에 잠금 설정을 읽어도 잠겨야 한다.
    func testLateLock() {
        launch(["-reset", "-demo", "-late-lock"])
        XCTAssertEqual(label("remaining"), "500,000원")
        XCTAssertTrue(app.staticTexts["가계부가 잠겨 있습니다"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["잠금 풀기"].exists)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(app.staticTexts["remaining"].isHittable)
        shot("lock")
    }

    func testDemoScreens() {
        launch(["-reset", "-demo"])
        XCTAssertEqual(label("remaining"), "500,000원")
        shot("1-home")
        app.swipeUp()
        shot("2-home-bottom")
        tab("내역"); shot("3-entries")
        tab("계획"); shot("4-plan")
        app.swipeUp(); shot("5-plan-bottom")
        tab("설정"); shot("6-settings")
        app.buttons["예외 규칙"].tap()
        app.buttons["규칙 추가"].tap()
        Thread.sleep(forTimeInterval: 1)
        shot("7-rule")
    }

    /// 자동으로 기록된 거래를 보고, 애매한 알림을 확인함에서 하나씩 정리한다.
    func testInbox() {
        launch(["-reset", "-demo", "-notices"])
        XCTAssertEqual(label("remaining"), "492,200원")
        shot("n1-home")
        app.buttons["확인할 알림 5개"].tap()
        XCTAssertTrue(app.staticTexts["확인하기 전에는 합계에 들어가지 않습니다."].waitForExistence(timeout: 5))
        shot("n2-inbox")

        open("카드값으로", then: "카드값이에요", picture: "n3-card")
        open("같은 결제일", then: "같은 결제예요", picture: "n4-same")
        open("원래 결제를", then: "환불로 기록할게요", picture: "n5-refund")
        open("내 통장끼리", then: "내 통장끼리 옮겼어요", picture: "n6-move")
        open("읽지 못한", then: "직접 고쳐서 기록", picture: "n7-unread")
        let amount = app.textFields["amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap(); amount.typeText("17000")
        app.buttons["save"].tap()
        XCTAssertTrue(app.staticTexts["확인할 알림이 없습니다"].waitForExistence(timeout: 5))
        tab("홈")
        // 492,200 + 환불 12,000 - 해외결제 17,000. 카드값, 중복, 이동은 세지 않는다.
        XCTAssertEqual(label("remaining"), "487,200원")

        app.swipeUp()
        shot("n9-home")
    }

    /// 상품권 잔액을 넣고, 줄어든 만큼 실제 부담으로 기록되는지 본다.
    func testVoucher() {
        launch(["-reset", "-demo"])
        XCTAssertEqual(label("remaining"), "500,000원")
        tab("설정")
        XCTAssertTrue(app.buttons["카드·통장"].firstMatch.waitForExistence(timeout: 90))
        app.buttons["카드·통장"].firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "푸른장터")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let actual = app.textFields["actual"]
        XCTAssertTrue(actual.waitForExistence(timeout: 5))
        actual.tap(); actual.typeText("100000")
        shot("v1-charge")
        app.buttons["100,000원 충전한 것으로 기록"].tap()
        actual.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        actual.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "80000")
        let spent = app.buttons["20,000원 쓴 것으로 기록"]
        XCTAssertTrue(spent.waitForExistence(timeout: 5))
        shot("v2-spent")
        spent.tap()
        app.buttons["닫기"].tap()
        tab("홈")
        // 500,000원에서 상품권 20,000원의 실제 부담 18,000원만 빠진다.
        XCTAssertEqual(label("remaining"), "482,000원")
        let title = app.staticTexts["상품권 잔액"]
        for _ in 0..<4 where !title.isHittable { app.swipeUp() }
        XCTAssertTrue(title.exists)
        shot("v3-home")
        app.swipeUp()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "푸른장터 사용")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["상품권 금액"].waitForExistence(timeout: 5))
        shot("v4-entry")
    }

    /// 등록용 이름은 영어지만 홈 화면에는 "가계부"로 보여야 한다.
    func testHomeName() {
        launch(["-reset"])
        XCUIDevice.shared.press(.home)
        let icon = XCUIApplication(bundleIdentifier: "com.apple.springboard").icons["가계부"].firstMatch
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        shot("n1-home")
    }

    /// 만료가 가까우면 홈에 보이고, 알림을 켜면 실제로 예약되는지 본다.
    /// 이름 순서로 돌기 때문에, 가상 아이폰이 충분히 안정된 맨 마지막에 돈다.
    func testWeeklyExpiry() {
        launch(["-reset", "-demo", "-expiring"])
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "만료됩니다")).firstMatch
            .waitForExistence(timeout: 5))
        shot("e1-home")
        tab("설정")
        app.swipeUp()
        let allow = app.buttons["만료 알림 켜기"]
        XCTAssertTrue(allow.waitForExistence(timeout: 10))
        shot("e2-before")
        allow.tap()
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        let asked = alert.waitForExistence(timeout: 240)
        shot("e2-alert")
        XCTAssertTrue(asked, "알림 허용 창이 뜨지 않음")
        alert.buttons.element(boundBy: 1).tap()
        // 실제로 예약된 알림의 시각이 나와야 한다.
        let next = app.staticTexts.matching(NSPredicate(
            format: "label BEGINSWITH %@ AND label CONTAINS %@", "다음 알림", "월")).firstMatch
        // 예약하는 동안 화면에 물어보면 가상 아이폰이 통째로 답하지 않게 된다. 먼저 묻지 않고 기다린다.
        Thread.sleep(forTimeInterval: 90)
        for _ in 0..<30 where !next.exists { Thread.sleep(forTimeInterval: 5) }
        if !next.exists {
            shot("e2-missing")
            print("RESULT 설정 화면:", app.staticTexts.allElementsBoundByIndex.map(\.label))
        }
        XCTAssertTrue(next.exists, "다음 알림 시각이 나오지 않음")
        shot("e2-settings")
    }

    private func open(_ row: String, then button: String, picture: String) {
        let item = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", row)).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), row)
        item.tap()
        let choice = app.buttons[button]
        XCTAssertTrue(choice.waitForExistence(timeout: 5), button)
        shot(picture)
        choice.tap()
    }

    /// 홈 화면에서 결제가 올 때마다 아일랜드가 크게 펼쳐지는지 본다. 움직임은 녹화 영상으로 확인한다.
    func testIsland() {
        launch(["-reset", "-demo"])
        tab("설정")
        app.swipeUp()
        app.buttons["자동 기록 점검"].tap()
        let later = app.buttons["5초 뒤 가짜 결제 80,000원"]
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // 시뮬레이터가 바쁘면 시스템이 펼침을 건너뛰기도 해서, 매번 펼쳐지는지는 실제 폰에서 확인한다.
        var expanded = 0
        for round in 0..<3 {
            XCTAssertTrue(later.waitForExistence(timeout: 5))
            later.tap()
            XCUIDevice.shared.press(.home)
            // "남은 돈"은 펼쳐진 모습에만 있다.
            let opened = home.staticTexts["남은 돈"].waitForExistence(timeout: 15)
            print("RESULT \(round + 1)번째 \(opened ? "펼쳐짐" : "안 펼쳐짐")")
            if opened {
                expanded += 1
                XCTAssertTrue(home.staticTexts["420,000원"].waitForExistence(timeout: 5), "\(round + 1)번째 남은 돈이 다름")
            } else if !home.staticTexts["-80,000원"].waitForExistence(timeout: 45) {
                // 앱이 무엇을 했다고 기록했는지 남긴다.
                shot("i-missing")
                app.activate()
                app.swipeUp()
                let records = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "아일랜드 "))
                print("RESULT 앱 기록:", records.allElementsBoundByIndex.map(\.label))
                shot("i-record")
                XCTFail("\(round + 1)번째 결제가 아일랜드에 나오지 않음")
            }
            shot("i-expanded")
            Thread.sleep(forTimeInterval: 6)
            shot("i-compact")
            app.activate()
        }
        XCTAssertGreaterThan(expanded, 0, "한 번도 펼쳐지지 않음")
    }

    /// 거래를 모두 골라 분류를 바꾸고, 골라 보고, 한꺼번에 지운다.
    func testBulk() {
        launch(["-reset", "-demo"])
        XCTAssertEqual(label("dailyLeft"), "50,000원 남음")
        tab("내역")
        app.buttons["선택"].tap()
        XCTAssertTrue(app.buttons["모두 선택"].waitForExistence(timeout: 5))
        app.buttons["모두 선택"].tap()
        XCTAssertTrue(app.staticTexts["8개 선택"].firstMatch.waitForExistence(timeout: 5))
        shot("s1-select")
        app.buttons["분류"].firstMatch.tap()
        XCTAssertTrue(app.buttons["쇼핑"].waitForExistence(timeout: 5))
        app.buttons["쇼핑"].tap()
        shot("s2-category")
        app.buttons["바꾸기"].tap()
        XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "6개를 바꿨습니다"))
            .firstMatch.waitForExistence(timeout: 5), "입금과 이동은 분류가 없다")
        app.alerts.buttons["확인"].tap()
        app.buttons["골라 보기"].firstMatch.tap()
        XCTAssertTrue(app.buttons["쇼핑"].firstMatch.waitForExistence(timeout: 5))
        shot("s3-filter")
        app.buttons["쇼핑"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "6개 ·")).firstMatch.waitForExistence(timeout: 5))
        shot("s4-filtered")
        app.buttons["모두 보기"].firstMatch.tap()
        app.buttons["선택"].tap()
        app.buttons["모두 선택"].tap()
        app.buttons["종류"].firstMatch.tap()
        let move = app.buttons["내 통장 이동"].firstMatch
        XCTAssertTrue(move.waitForExistence(timeout: 5))
        XCTAssertTrue(move.isHittable, "밀지 않아도 모든 종류가 보여야 한다")
        move.tap()
        shot("s6-type")
        app.buttons["취소"].tap()
        app.buttons["완료"].tap()
        app.buttons["선택"].tap()
        app.buttons["모두 선택"].tap()
        app.buttons["지우기"].firstMatch.tap()
        let sure = app.buttons["8개 지우기"].firstMatch
        XCTAssertTrue(sure.waitForExistence(timeout: 5))
        shot("s5-delete")
        sure.tap()
        XCTAssertTrue(app.staticTexts["이 기간에는 거래가 없습니다."].waitForExistence(timeout: 5))
        tab("홈")
        XCTAssertEqual(label("remaining"), "800,000원")
    }

    /// 지우기를 누르면 확인 창이 누른 버튼 바로 위에 뜨고, 위쪽 공간이 모자라면 아래에 떠야 한다.
    func testPopups() {
        launch(["-reset", "-demo", "-restore"])
        XCTAssertEqual(label("remaining"), "500,000원")

        tab("내역")
        tapRow("영화관")
        ask("거래 지우기", then: "지우기", picture: "p1-entry")
        app.buttons["취소"].firstMatch.tap()

        app.buttons["선택"].tap()
        app.buttons["모두 선택"].tap()
        ask("지우기", then: "8개 지우기", picture: "p2-bulk")
        app.buttons["완료"].tap()

        tab("계획")
        tapRow("통신비")
        ask("지우기", then: "지우기", picture: "p3-plan")
        app.buttons["취소"].firstMatch.tap()
        tapRow("식비")
        ask("분류 지우기", then: "지우기", picture: "p4-category")
        app.buttons["취소"].firstMatch.tap()

        tab("설정")
        ask("백업에서 복원", then: "바꾸기", picture: "p6-restore")
        app.buttons["카드·통장"].tap()
        tapRow("현금")
        ask("지우기", then: "지우기", picture: "p5-account")
        app.buttons["닫기"].firstMatch.tap()
        XCTAssertTrue(app.buttons["카드·통장 추가"].waitForExistence(timeout: 5))
    }

    func testPopupBelow() {
        launch(["-reset", "-demo", "-restore", "-no-room-above"])
        tab("설정")
        ask("백업에서 복원", then: "바꾸기", picture: "p9-below", below: true)
        app.buttons["백업에서 복원"].tap()
        let sure = app.buttons["바꾸기"].firstMatch
        XCTAssertTrue(sure.waitForExistence(timeout: 5))
        sure.tap()
        XCTAssertTrue(app.alerts.staticTexts["복원했습니다. 거래 8개가 있습니다."].waitForExistence(timeout: 10), "확인을 눌러야 복원된다")
        app.alerts.buttons["확인"].tap()
        tab("내역")
        app.buttons["선택"].tap()
        app.buttons["모두 선택"].tap()
        app.buttons["통장"].firstMatch.tap()
        XCTAssertTrue(app.buttons["안 정함"].waitForExistence(timeout: 5))
        shot("p10-menu")
    }

    /// 처음 보는 앱의 알림을 카드·통장에 잇고, 단축어 앱으로 넘어간다.
    func testShortcutSetup() {
        // 단축어 앱을 한국어로 먼저 켜 두고 첫 안내를 넘긴다.
        let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
        shortcuts.launchArguments = ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        shortcuts.launch()
        if shortcuts.buttons["계속"].waitForExistence(timeout: 40) { shortcuts.buttons["계속"].tap() }
        Thread.sleep(forTimeInterval: 30)
        launch(["-reset", "-demo", "-new-app"])
        let ask = app.buttons["새 앱 1개의 카드·통장 고르기"].firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 10))
        shot("k1-home")
        ask.tap()
        tapRow("com.example.hanbit")
        XCTAssertTrue(app.buttons["다라뱅크"].firstMatch.waitForExistence(timeout: 5))
        shot("k2-pick")
        app.buttons["다라뱅크"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["연결한 앱"].waitForExistence(timeout: 5))
        // 한 앱에 통장을 하나 더 잇는다.
        tapRow("com.example.hanbit")
        XCTAssertTrue(app.buttons["한빛"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["한빛"].firstMatch.tap()
        let both = app.buttons.matching(NSPredicate(format: "label CONTAINS '한빛, 다라뱅크'")).firstMatch
        XCTAssertTrue(both.waitForExistence(timeout: 5), "두 통장이 함께 이어져야 한다")
        shot("k2-both")
        app.buttons["단축어를 직접 만드는 순서"].firstMatch.tap()
        shot("k3-linked")
        // 아래쪽을 보느라 화면이 내려가 있으면 버튼이 없으므로 맨 위로 올린다.
        app.swipeDown(); app.swipeDown()
        XCTAssertTrue(app.staticTexts["누른 다음"].waitForExistence(timeout: 10))
        app.buttons.matching(NSPredicate(format: "label == %@", "단축어 설정")).allElementsBoundByIndex
            .first { $0.frame.width > 200 }?.tap()
        // 서명된 파일을 받아 아이폰의 "다음으로 열기" 메뉴에 단축어 앱이 나오는지 본다.
        let add = shortcuts.buttons.matching(NSPredicate(format: "label IN {'단축어 추가', 'Add Shortcut'}")).firstMatch
        // 메뉴의 내용을 물어보면 가상 아이폰이 몇 분씩 답하지 않는다. 늘 같은 자리에 뜨므로 자리로 누른다.
        // 여러 번 누르면 추가 화면이 겹치므로 한참 기다려도 안 열릴 때만 다시 누른다.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 where shortcuts.state != .runningForeground {
            Thread.sleep(forTimeInterval: 25)
            shot("k4-menu")
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.175, dy: 0.785)).tap()
            _ = shortcuts.wait(for: .runningForeground, timeout: 240)
        }
        XCTAssertTrue(add.waitForExistence(timeout: 60), "단축어 추가 버튼이 나와야 한다")
        shot("k5-add")
        add.tap()
        Thread.sleep(forTimeInterval: 8)
        shot("k6-added")
        // 추가한 뒤에도 ‘단축어 추가’ 화면이 앞에 남아 있으면 닫는다. 단축어는 이미 들어가 뒤에 열려 있다.
        for _ in 0..<3 where add.exists {
            print("RESULT 추가 화면이 남아 있어 취소로 닫음")
            shortcuts.buttons["취소"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 4)
            shot("k6-closed")
        }
        print("TREE 추가한 뒤\n\(shortcuts.debugDescription)")
        // 편집 화면에서 알림을 받을 앱을 두 개 고른다.
        func step(_ element: XCUIElement, _ name: String) {
            let found = element.waitForExistence(timeout: 20)
            if found { element.tap() }
            Thread.sleep(forTimeInterval: 5)
            shot("k7-\(name)")
            print("RESULT \(name) \(found ? "누름" : "없음")\nTREE \(name)\n\(shortcuts.debugDescription)")
            XCTAssertTrue(found, name)
        }
        func row(_ name: String) -> XCUIElement {
            shortcuts.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND elementType IN {9, 48, 75}", name)).firstMatch
        }
        // 추가한 단축어는 편집 화면으로 바로 열리기도 하고, 편집 버튼을 눌러야 하기도 한다.
        let edit = shortcuts.buttons.matching(NSPredicate(format: "label IN {'편집기', '편집'}")).firstMatch
        if edit.waitForExistence(timeout: 5) { step(edit, "1edit") } else { print("RESULT 편집 화면이 바로 열림") }
        if !shortcuts.buttons["enum"].firstMatch.waitForExistence(timeout: 5) {
            // 서명 서비스가 자동화를 빼 버린 파일이면 직접 넣는다.
            print("RESULT 받은 단축어에 자동화가 없음")
            step(shortcuts.searchFields.firstMatch, "1search")
            let tip = shortcuts.buttons["Continue"].firstMatch
            if tip.exists, tip.isHittable { tip.tap() }
            step(row("자동화"), "1automation")
            for _ in 0..<5 where !(row("알림").exists && row("알림").isHittable) { shortcuts.swipeUp(velocity: .slow) }
            step(row("알림"), "1notification")
        }
        step(shortcuts.buttons["enum"].firstMatch, "2apps")
        step(row("가계부"), "3first")
        step(shortcuts.buttons["_array_add_"].firstMatch, "4plus")
        step(row("미리 알림"), "5second")
        // 받은 단축어의 자동화는 꺼진 채로 들어온다. 화살표를 눌러 펼치고 토글을 켠다.
        let off = shortcuts.staticTexts["자동화가 꺼져 있음"].firstMatch
        step(shortcuts.buttons["확장"].firstMatch, "6expand")
        print("RESULT 스위치: \(shortcuts.switches.allElementsBoundByIndex.map { "\($0.label)=\($0.value ?? "")" })")
        let toggle = shortcuts.switches.firstMatch
        XCTAssertTrue(toggle.exists, "토글 없음")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 4)
        shot("k7-7toggle")
        print("TREE 7toggle\n\(shortcuts.debugDescription)")
        XCTAssertFalse(off.exists, "자동화가 켜져야 한다")
        // 한 번 실행하고, 물어보면 허락한다.
        step(shortcuts.buttons["재생"].firstMatch, "8run")
        // 허락을 묻는 창은 단축어 앱이 아니라 아이폰이 화면 위에 띄운다.
        for index in 0..<2 {
            let yes = springboard.buttons.matching(NSPredicate(format: "label IN {'허용', '항상 허용', '확인', '완료', 'Allow', 'Always Allow', 'OK', 'Done'}")).firstMatch
            guard yes.waitForExistence(timeout: 25), yes.isHittable else { break }
            print("RESULT 물음에 답함 \(yes.label)")
            yes.tap()
            Thread.sleep(forTimeInterval: 3)
            shot("k7-9answer\(index)")
        }
        let linked = shortcuts.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '연결됐습니다'")).firstMatch
        XCTAssertTrue(linked.waitForExistence(timeout: 90), "실행이 끝나야 한다")
        shot("k7-9linked")

        // 가계부가 결제 알림을 보내는 앱인 척한다. 단축어가 받아서 기록해야 한다.
        launch(["-reset", "-demo", "-ask-notice"])
        let allow = springboard.alerts.buttons.matching(NSPredicate(format: "label IN {'Allow', '허용'}")).firstMatch
        if allow.waitForExistence(timeout: 60) { allow.tap() }
        Thread.sleep(forTimeInterval: 5)
        // 켠 직후와, 단축어 편집 화면에서 나간 뒤에도 기록되는지 본다.
        XCTAssertTrue(arrives("동네책방", 7_000), "켠 직후의 알림이 기록되어야 한다")
        shortcuts.activate()
        Thread.sleep(forTimeInterval: 4)
        let back = shortcuts.buttons["BackButton"].firstMatch
        if back.waitForExistence(timeout: 10) { back.tap() }
        shot("k8-done")
        XCTAssertTrue(arrives("문구점", 9_000), "나간 뒤의 알림이 기록되어야 한다")
    }

    /// 홈 화면에서 결제 알림을 받고, 가계부를 열어 기록됐는지 본다.
    private func arrives(_ shop: String, _ amount: Int) -> Bool {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        sendNotice(shop, amount)
        for index in 0..<10 {
            Thread.sleep(forTimeInterval: 3)
            if index % 3 == 0 { shot("k9-\(amount)-\(index)") }
            // 처음에는 실행해도 되는지 아이폰이 물을 수 있다.
            let yes = springboard.buttons.matching(NSPredicate(format: "label IN {'Allow', 'Always Allow', '허용', '항상 허용', 'Run', '실행'}")).firstMatch
            if yes.exists, yes.isHittable { print("RESULT 물음에 답함 \(yes.label)"); yes.tap() }
        }
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 90))
        app.tabBars.buttons["내역"].tap()
        let found = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", shop)).firstMatch
            // 단축어는 알림을 바로 받아도 실행을 1분쯤 늦게 할 때가 있다.
            .waitForExistence(timeout: 180)
        shot("k10-\(amount)")
        print("RESULT \(shop) \(found ? "기록됨" : "기록 안 됨")")
        return found
    }

    /// 맥(run-test.sh)이 이 파일을 보고 가계부 앱의 알림을 가상 아이폰에 보낸다.
    private func sendNotice(_ shop: String, _ amount: Int) {
        let payload = ##"{"aps":{"alert":{"title":"한빛","body":"\##(shop)에서 \##(amount)원 결제했어요"},"sound":"default"}}"##
        XCTAssertNoThrow(try Data(payload.utf8).write(to: URL(fileURLWithPath: "/tmp/budget-push.json"), options: .atomic))
    }

    private func tapRow(_ name: String) {
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), name)
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
    }

    /// 버튼을 눌러 뜬 확인 버튼의 위치를 재고, 바깥을 눌러 닫는다.
    private func ask(_ name: String, then confirm: String, picture: String, below: Bool = false) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), name)
        for _ in 0..<4 where !button.isHittable { app.swipeUp() }
        let from = button.frame
        button.tap()
        let same = app.buttons.matching(NSPredicate(format: "label == %@", confirm))
        var shown: CGRect?
        for _ in 0..<20 where shown == nil {
            Thread.sleep(forTimeInterval: 0.5)
            shown = same.allElementsBoundByIndex.map(\.frame).first { !$0.isEmpty && abs($0.midY - from.midY) > 5 }
        }
        shot(picture)
        guard let shown else { return XCTFail("\(name): 확인 창이 뜨지 않음") }
        let gap = below ? shown.minY - from.maxY : from.minY - shown.maxY
        print("RESULT \(name) 누른 곳 \(from) 확인 버튼 \(shown) \(below ? "아래" : "위")로 \(gap)")
        XCTAssertGreaterThanOrEqual(gap, -1, "\(name): 확인 창이 \(below ? "아래" : "위")에 뜨지 않음")
        let phone = app.frame
        XCTAssertEqual(shown.midX, phone.midX, accuracy: 6, "\(name): 확인 창이 가운데에 있지 않음")
        XCTAssertGreaterThan(shown.width, phone.width - 80, "\(name): 확인 창이 양옆에 맞지 않음")
        XCTAssertLessThan(gap, below ? 150 : 60, "\(name): 확인 창이 누른 버튼에서 멀다")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        for _ in 0..<10 where same.count > (name == confirm ? 1 : 0) { Thread.sleep(forTimeInterval: 0.5) }
    }

    // MARK: 정해 둔 흐름을 벗어난 사용

    private func openEditor(amount typed: String, name: String = "") {
        app.buttons["addEntry"].tap()
        let amount = app.textFields["amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 10), "거래 추가 창이 열리지 않음")
        amount.tap(); amount.typeText(typed)
        guard !name.isEmpty else { return }
        let merchant = app.textFields["merchant"]
        merchant.tap(); merchant.typeText(name)
    }

    private func reopen() {
        app.terminate()
        launch([])
        _ = label("remaining")
    }

    /// 입력칸에 코드, 이모지, 아주 큰 수, 빈칸을 넣는다.
    func testWeirdInput() {
        launch(["-reset", "-demo"])
        let code = "'; DROP TABLE x; <b>%@</b> {\"a\":1} 🐷"
        openEditor(amount: "a-5.5e0<0>x", name: code)
        XCTAssertEqual(app.textFields["amount"].value as? String, "5,500", "숫자만 남아야 한다")
        shot("w1-code")
        app.buttons["save"].tap()
        XCTAssertEqual(label("remaining"), "494,500원")

        openEditor(amount: "0", name: "zero")
        XCTAssertFalse(app.buttons["save"].isEnabled, "0원은 저장할 수 없다")
        app.buttons["취소"].firstMatch.tap()

        openEditor(amount: String(repeating: "9", count: 20), name: String(repeating: "long", count: 40))
        XCTAssertEqual(app.textFields["amount"].value as? String, "999,999,999,999", "가장 큰 금액에서 멈춘다")
        app.buttons["save"].tap()
        XCTAssertEqual(label("remaining"), "-999,999,505,499원")
        shot("w2-huge")

        tab("계획")
        app.buttons["수입 추가"].tap()
        let name = app.textFields["planName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("   ")
        let planAmount = app.textFields["planAmount"]
        planAmount.tap(); planAmount.typeText("1000")
        XCTAssertFalse(app.buttons["savePlan"].isEnabled, "빈칸만 있는 이름은 저장할 수 없다")
        app.buttons["취소"].firstMatch.tap()

        tab("내역")
        let search = app.searchFields.firstMatch
        if !search.waitForExistence(timeout: 3) { app.swipeDown() }
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap(); search.typeText("[(.*+?\\")
        XCTAssertTrue(app.staticTexts["찾은 거래가 없습니다."].waitForExistence(timeout: 5))
        shot("w3-search")

        reopen()
        XCTAssertEqual(label("remaining"), "-999,999,505,499원", "껐다 켜도 그대로여야 한다")
        tab("내역")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "DROP TABLE")).firstMatch.waitForExistence(timeout: 5))
        shot("w4-reopened")
    }

    /// 입력하거나 저장하거나 지우는 도중에 앱을 강제로 끄고, 홈으로 나갔다 오고, 뒤로 간다.
    func testInterruptions() {
        launch(["-reset", "-demo"])
        openEditor(amount: "5500", name: "half")
        reopen()
        XCTAssertEqual(label("remaining"), "500,000원", "쓰다 만 거래는 기록되지 않는다")

        openEditor(amount: "5500", name: "saved")
        app.buttons["save"].tap()
        reopen()
        XCTAssertEqual(label("remaining"), "494,500원", "저장을 누르자마자 꺼도 한 번만 기록된다")

        openEditor(amount: "1000", name: "twice")
        app.buttons["save"].doubleTap()
        XCTAssertEqual(label("remaining"), "493,500원", "저장을 두 번 눌러도 한 번만 기록된다")

        openEditor(amount: "2000", name: "stay")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        app.activate()
        XCTAssertTrue(app.textFields["amount"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["amount"].value as? String, "2,000", "나갔다 와도 쓰던 내용이 남는다")
        XCTAssertEqual(app.textFields["merchant"].value as? String, "stay")
        shot("i1-back")
        app.buttons["취소"].firstMatch.tap()
        XCTAssertEqual(label("remaining"), "493,500원", "취소하면 기록되지 않는다")

        tab("내역")
        tapRow("영화관")
        app.buttons["거래 지우기"].firstMatch.tap()
        XCTAssertTrue(app.buttons["지우기"].firstMatch.waitForExistence(timeout: 5))
        shot("i2-asking")
        reopen()
        XCTAssertEqual(label("remaining"), "493,500원", "확인 창에서 끄면 지워지지 않는다")

        // 설정 안쪽 화면을 열어 둔 채 탭을 빠르게 오가고 화면 왼쪽을 밀어 뒤로 간다.
        tab("설정")
        app.buttons["카드·통장"].tap()
        XCTAssertTrue(app.buttons["카드·통장 추가"].waitForExistence(timeout: 5))
        for name in ["홈", "내역", "계획", "확인함", "설정", "홈", "설정"] { tab(name) }
        XCTAssertTrue(app.buttons["카드·통장 추가"].waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(app.buttons["예외 규칙"].waitForExistence(timeout: 5), "왼쪽을 밀면 설정으로 돌아간다")
    }

    /// 쓰던 창을 실수로 아래로 밀어도 내용이 말없이 사라지면 안 된다.
    func testSwipeAwayKeepsDraft() {
        launch(["-reset", "-demo"])
        openEditor(amount: "5500", name: "swipe")
        app.navigationBars["거래 추가"].firstMatch
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        Thread.sleep(forTimeInterval: 2)
        shot("i3-swiped")
        XCTAssertTrue(app.textFields["amount"].exists, "쓰던 내용이 있으면 아래로 밀어도 창이 닫히지 않는다")
    }

    /// 저장에 실패하면 이유를 알려 주고 쓰던 내용을 남긴다.
    func testSaveFailureIsShown() {
        launch(["-save-fails"])
        openEditor(amount: "5500", name: "fail")
        app.buttons["save"].tap()
        let alert = app.alerts["확인해 주세요"]
        let shown = alert.waitForExistence(timeout: 8)
        shot("i4-failed")
        XCTAssertTrue(shown, "저장하지 못했다고 알려야 한다")
        alert.buttons["확인"].tap()
        XCTAssertEqual(app.textFields["amount"].value as? String, "5,500", "쓰던 내용은 남아야 한다")
    }

    /// 지우기나 한꺼번에 바꾸기를 저장하지 못하면 창이 닫히지 않고 이유가 보여야 한다.
    func testFailedChangesStayOpen() {
        launch(["-demo", "-save-breaks"])
        func confirmFailure(_ picture: String) {
            let alert = app.alerts["확인해 주세요"]
            XCTAssertTrue(alert.waitForExistence(timeout: 8), "저장하지 못했다고 알려야 한다")
            shot(picture)
            alert.buttons["확인"].tap()
        }
        tab("내역")
        tapRow("영화관")
        app.buttons["거래 지우기"].firstMatch.tap()
        let sure = app.buttons["지우기"].firstMatch
        XCTAssertTrue(sure.waitForExistence(timeout: 5))
        sure.tap()
        confirmFailure("i5-delete-failed")
        XCTAssertTrue(app.buttons["거래 지우기"].firstMatch.exists, "창이 남아 있어야 한다")
        app.buttons["취소"].firstMatch.tap()

        app.buttons["선택"].tap()
        app.buttons["모두 선택"].tap()
        app.buttons["분류"].firstMatch.tap()
        XCTAssertTrue(app.buttons["쇼핑"].waitForExistence(timeout: 5))
        app.buttons["쇼핑"].tap()
        app.buttons["바꾸기"].tap()
        confirmFailure("i6-bulk-failed")
        XCTAssertTrue(app.buttons["바꾸기"].exists, "창이 남아 있어야 한다")
        app.buttons["취소"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["8개 선택"].firstMatch.waitForExistence(timeout: 5), "고른 거래도 그대로다")
    }

    /// 빈 앱에서 시작해 수입, 지출, 하루 한도를 넣고 껐다 켜도 남는지 본다.
    func testFirstUseFlow() {
        launch(["-reset"])
        XCTAssertEqual(label("remaining"), "0원")
        shot("a-empty")

        tab("계획")
        app.buttons["수입 추가"].tap()
        let name = app.textFields["planName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Pay")
        let planAmount = app.textFields["planAmount"]
        planAmount.tap(); planAmount.typeText("1000000")
        XCTAssertEqual(planAmount.value as? String, "1,000,000")
        app.buttons["savePlan"].tap()

        tab("홈")
        XCTAssertEqual(label("remaining"), "1,000,000원")
        XCTAssertTrue(app.staticTexts["dailyLeft"].exists, "한도를 정하지 않아도 하루에 쓸 돈을 계산한다")

        app.buttons["addEntry"].tap()
        let amount = app.textFields["amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["save"].isEnabled)
        amount.tap(); amount.typeText("5500")
        let merchant = app.textFields["merchant"]
        merchant.tap(); merchant.typeText("Cafe")
        // 뒤에 있는 홈과 계획 화면에도 "고정 지출" 글자가 있어서, 고르는 칸(버튼)만 찾는다.
        XCTAssertFalse(app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@ AND NOT label CONTAINS %@", "고정 지출", "추가")).firstMatch.exists)
        let category = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label BEGINSWITH %@", "category", "분류, ")).firstMatch
        XCTAssertTrue(category.waitForExistence(timeout: 5), "분류를 고르는 칸이 없다")
        category.tap()
        XCTAssertTrue(app.buttons["쇼핑"].firstMatch.waitForExistence(timeout: 5))
        shot("b-category")
        app.buttons["쇼핑"].firstMatch.tap()
        shot("b-editor")
        app.buttons["save"].tap()
        XCTAssertEqual(label("remaining"), "994,500원")

        tab("계획")
        app.buttons["goals"].tap()
        let daily = app.textFields["하루 한도"]
        XCTAssertTrue(daily.waitForExistence(timeout: 5))
        daily.tap(); daily.typeText("5500")
        shot("c-goals")
        app.buttons["저장"].tap()
        tab("홈")
        XCTAssertEqual(label("dailyLeft"), "0원 남음")

        app.terminate()
        launch([])
        XCTAssertEqual(label("remaining"), "994,500원")
        XCTAssertEqual(label("dailyLeft"), "0원 남음")
        shot("d-relaunched")
    }
}
