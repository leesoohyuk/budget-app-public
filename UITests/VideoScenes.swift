import XCTest

/// 앱이 움직이는 모습을 녹화하는 장면. 장면마다 새로 시작하고, 화면의 금액을 기대한 값과 비교해 함께 적는다.
/// 녹화와 자막은 맥과 PC에서 붙이므로, 언제 무엇을 눌렀는지 파일로 남긴다.
final class VideoScenes: XCTestCase {
    private let app = XCUIApplication()
    private let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private let folder = URL(fileURLWithPath: "/tmp/budget-video")
    private var number = ""
    private var different: [String] = []

    override func setUp() { continueAfterFailure = false }

    private var launching = false
    private var launchFailed = false

    override func record(_ issue: XCTIssue) {
        if launching {
            launchFailed = true
            print("RESULT \(number) 다시 켬:", issue.compactDescription)
        } else { super.record(issue) }
    }

    /// 가상 아이폰이 화면 질문에 답하지 않아도 장면을 끝까지 찍는다. 답을 못 들으면 false.
    private func answers(_ question: () -> Bool) -> Bool {
        launching = true; launchFailed = false; continueAfterFailure = true
        defer { launching = false; continueAfterFailure = false }
        let yes = question()
        return yes && !launchFailed
    }

    // MARK: 녹화와 기록

    private func log(_ kind: String, _ parts: String...) {
        let line = ([String(format: "%.3f", Date().timeIntervalSince1970), kind] + parts).joined(separator: "|")
            .replacingOccurrences(of: "\n", with: " ") + "\n"
        print("EVENT|\(number)|\(line)", terminator: "")
        fflush(stdout)
        let file = folder.appendingPathComponent("\(number).log")
        if let handle = try? FileHandle(forWritingTo: file) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else { try? Data(line.utf8).write(to: file) }
    }

    /// 맥 쪽 녹화기에 부탁하고 시작할 때까지 기다린다.
    private func ask(_ request: String, until answer: String, seconds: Int) {
        try? Data().write(to: folder.appendingPathComponent("\(number).\(request)"))
        let file = folder.appendingPathComponent("\(number).\(answer)").path
        for _ in 0..<seconds * 4 where !FileManager.default.fileExists(atPath: file) { Thread.sleep(forTimeInterval: 0.25) }
        if !FileManager.default.fileExists(atPath: file) { print("RESULT \(number) 녹화기 응답 없음: \(answer)") }
    }

    private func scene(_ number: String, _ title: String, _ arguments: [String] = ["-reset", "-demo"], feed: [String] = []) {
        self.number = number
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if !arguments.isEmpty { launch(arguments, feed: feed) }
        ask("start", until: "ready", seconds: 60)
        log("scene", title)
        addTeardownBlock { [self] in
            log("end")
            Thread.sleep(forTimeInterval: 1)
            ask("stop", until: "done", seconds: 90)
            if !different.isEmpty { XCTFail("기대와 다름: \(different.joined(separator: ", "))") }
        }
    }

    private func launch(_ extra: [String], feed: [String] = []) {
        app.launchArguments = ["-uitest", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"] + extra
        app.launchEnvironment["FEED"] = feed.joined(separator: "||")
        // 느린 맥에서는 앞 장면의 앱을 끄지 못할 때가 있어 다시 켠다.
        launching = true
        continueAfterFailure = true
        for _ in 0..<4 {
            launchFailed = false
            app.launch()
            if !launchFailed { break }
            Thread.sleep(forTimeInterval: 8)
        }
        launching = false
        continueAfterFailure = false
        XCTAssertFalse(launchFailed, "앱을 켜지 못함")
        _ = app.staticTexts["remaining"].waitForExistence(timeout: 60)
    }

    /// 자막을 띄우고 읽을 시간을 준다. 녹화가 안 됐을 때를 대비해 사진도 남긴다.
    private func say(_ text: String, _ seconds: Double = 2.5) {
        log("say", text)
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "\(number)-\(text.prefix(12))"
        picture.lifetime = .keepAlways
        add(picture)
        Thread.sleep(forTimeInterval: seconds)
    }

    private func press(_ element: XCUIElement, _ name: String) {
        XCTAssertTrue(element.waitForExistence(timeout: 60), "\(name) 없음")
        for _ in 0..<6 where !element.isHittable {
            app.swipeUp(velocity: .slow)
            log("scroll")
        }
        let frame = element.frame
        log("aim", "\(Int(frame.midX))", "\(Int(frame.midY))", name)
        element.tap()
        log("tap", "\(Int(frame.midX))", "\(Int(frame.midY))", name)
        Thread.sleep(forTimeInterval: 1)
    }

    private func press(_ name: String) { press(app.buttons[name].firstMatch, name) }
    private func pressRow(_ part: String) {
        press(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch, part)
    }
    private func tab(_ name: String) { press(app.tabBars.buttons[name], name + " 탭") }

    /// 느린 맥에서는 눌러도 입력칸이 늦게 열린다. 열릴 때까지 기다리고, 안 열리면 다시 누른다.
    private func type(_ text: String, into input: XCUIElement) {
        for _ in 0..<4 {
            for _ in 0..<16 where (input.value(forKey: "hasKeyboardFocus") as? Bool) != true { Thread.sleep(forTimeInterval: 0.5) }
            if (input.value(forKey: "hasKeyboardFocus") as? Bool) == true { break }
            input.tap()
        }
        input.typeText(text)
    }

    private func write(_ text: String, in id: String, clear: Bool = false) {
        let field = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == %@ OR label == %@", id, id)).element(boundBy: 0)
        let input = app.textFields[id].exists ? app.textFields[id] : field
        press(input, "입력칸")
        if clear {
            input.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
            type(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10), into: input)
        }
        type(text, into: input)
        Thread.sleep(forTimeInterval: 1)
    }

    /// 틀려도 멈추지 않고 끝까지 찍은 뒤 실패로 알린다.
    private func check(_ id: String, _ expected: String, _ name: String) {
        let element = app.staticTexts[id]
        _ = element.waitForExistence(timeout: 60)
        for _ in 0..<20 where element.exists && element.label != expected { Thread.sleep(forTimeInterval: 0.5) }
        let actual = element.exists ? element.label : "안 보임"
        log("check", name, expected, actual)
        if actual != expected { different.append("\(number) \(name) 기대 \(expected) 실제 \(actual)") }
        Thread.sleep(forTimeInterval: 2.5)
    }

    private func remaining(_ expected: String) {
        let button = app.tabBars.buttons["홈"]
        if !button.isSelected { tab("홈") }
        for _ in 0..<4 where !app.staticTexts["remaining"].exists { app.swipeDown(velocity: .fast) }
        check("remaining", expected, "남은 돈")
    }

    /// 확인함의 붙여넣기 칸에 알림 글을 넣는다. 실제 알림이 왔을 때와 같은 코드로 처리된다.
    private func notice(_ text: String, expect status: String) {
        if !app.buttons["알림 글 붙여넣기"].exists { tab("확인함") }
        press("알림 글 붙여넣기")
        log("notice", text)
        let field = app.descendants(matching: .any)["notice"]
        XCTAssertTrue(field.waitForExistence(timeout: 60))
        field.tap()
        type(text, into: field)
        press(app.buttons["recordNotice"], "기록")
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 60), "결과 창 없음")
        let words = alert.staticTexts.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty }
        log("result", words.joined(separator: " · "))
        if !words.joined().contains(status) { different.append("\(number) ‘\(text)’ 기대 \(status) 실제 \(words)") }
        Thread.sleep(forTimeInterval: 3)
        press(alert.buttons["확인"], "확인")
        // 기록하지 않은 알림은 고쳐 넣을 수 있게 입력창이 남는다.
        if status == "기록 안 함" { press("닫기") }
        for _ in 0..<40 where field.exists { Thread.sleep(forTimeInterval: 0.25) }
    }

    private func goHome() {
        log("press-home")
        XCUIDevice.shared.press(.home)
    }

    private func island(_ note: String) {
        goHome()
        let opened = home.staticTexts["남은 돈"].waitForExistence(timeout: 20)
        log("island", opened ? "펼쳐짐" : "펼쳐지지 않음")
        say(note, 8)
    }

    // MARK: 장면

    func test01Open() {
        // 한 번 켜야 가상 아이폰에 앱이 깔린다. 기록은 남지 않는다.
        app.launch()
        _ = app.staticTexts["remaining"].waitForExistence(timeout: 60)
        app.terminate()
        scene("01", "아이콘을 눌러 처음 열기", [])
        goHome()
        let icon = home.icons["가계부"].firstMatch
        for _ in 0..<4 where !icon.isHittable { home.swipeLeft() }
        say("설치하고 처음 여는 상황입니다. 기록이 하나도 없습니다.")
        press(icon, "가계부 아이콘")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 90))
        check("remaining", "0원", "남은 돈")
        say("빈 화면입니다. 무엇부터 해야 할지 알 수 있는지 봐 주세요.", 4)
        tab("내역"); tab("확인함"); tab("설정"); tab("계획")
        say("계획에서 수입과 고정 지출을 넣습니다.")
        press("수입 추가")
        write("월급", in: "planName"); write("1500000", in: "planAmount")
        press(app.buttons["savePlan"], "저장")
        press("고정 지출 추가")
        write("월세", in: "planName"); write("400000", in: "planAmount")
        press(app.buttons["savePlan"], "저장")
        press(app.buttons["goals"], "저축과 하루 예산")
        write("200000", in: "먼저 떼어 둘 저축"); write("30000", in: "하루 예산")
        press("저장")
        say("1,500,000 - 월세 400,000 - 저축 200,000 = 900,000원이 되어야 합니다.")
        remaining("900,000원")
        check("dailyLeft", "오늘 30,000원 남음", "하루 예산")
        press(app.buttons["addEntry"], "거래 추가")
        say("직접 적기: 넣어야 할 칸이 많지 않은지 봐 주세요.")
        write("12000", in: "amount"); write("김밥집", in: "merchant")
        press(app.buttons["save"], "저장")
        remaining("888,000원")
        check("dailyLeft", "오늘 18,000원 남음", "하루 예산")
    }

    func test02Island() {
        scene("02", "결제 알림이 오면 저절로 기록", feed: ["한빛\n동네카페에서 5,500원 결제했어요", "한빛\n편의점에서 2,300원 결제했어요"])
        remaining("500,000원")
        say("앱을 닫아 둔 채로 ‘동네카페 5,500원 결제’ 알림이 옵니다.")
        island("아일랜드의 돼지 저금통에서 동전이 나갑니다.")
        app.activate()
        remaining("494,500원")
        island("이어서 ‘편의점 2,300원 결제’ 알림이 옵니다.")
        app.activate()
        remaining("492,200원")
        tab("내역")
        say("두 거래가 저절로 적혔습니다. 분류는 미분류로 남습니다.", 4)
    }

    func test03Ignored() {
        scene("03", "결제가 아닌 알림")
        say("광고, 한도 변경, 송금 요청을 차례로 넣습니다. 하나도 기록되면 안 됩니다.")
        notice("(광고) 한빛 5,000원 할인 쿠폰이 도착했어요", expect: "기록 안 함")
        notice("한빛 카드 한도가 3,000,000원으로 변경됐어요", expect: "기록 안 함")
        notice("한빛 30,000원 송금 요청이 왔어요", expect: "기록 안 함")
        remaining("500,000원")
    }

    func test04Duplicate() {
        scene("04", "같은 결제를 두 앱이 알릴 때")
        notice("한빛 동네카페에서 5,500원 결제했어요", expect: "기록함")
        notice("예시카드 동네카페 5,500원 승인", expect: "같은 결제")
        remaining("494,500원")
        say("두 번째는 세지 않고 확인함에 넣어 둡니다.")
        tab("확인함"); pressRow("같은 결제일")
        say("설명만 보고 무엇을 눌러야 할지 알 수 있는지 봐 주세요.", 4)
        press("같은 결제예요")
        remaining("494,500원")
    }

    func test05Refund() {
        scene("05", "결제 취소와 부분 취소")
        notice("한빛 서점에서 20,000원 결제했어요", expect: "기록함")
        remaining("480,000원")
        notice("한빛 서점 20,000원 결제취소", expect: "되돌림")
        remaining("500,000원")
        say("이번에는 30,000원 중 10,000원만 취소합니다.")
        notice("한빛 신발가게에서 30,000원 결제했어요", expect: "기록함")
        notice("한빛 신발가게 10,000원 부분취소", expect: "원래 결제를 찾지 못함")
        remaining("470,000원")
        tab("확인함"); pressRow("원래 결제를")
        say("금액이 달라 원래 결제를 못 찾습니다. 직접 골라야 합니다.", 4)
        press("환불로 기록할게요")
        remaining("480,000원")
    }

    func test06Unread() {
        scene("06", "읽지 못한 알림 직접 고치기")
        notice("다라뱅크 해외결제 USD 12.00 승인", expect: "확인")
        remaining("500,000원")
        tab("확인함"); pressRow("읽지 못한")
        say("달러라서 원화 금액을 모릅니다.")
        press("직접 고쳐서 기록")
        write("17000", in: "amount")
        press(app.buttons["save"], "저장")
        remaining("483,000원")
    }

    func test07Voucher() {
        scene("07", "충전식 상품권")
        say("10% 할인받아 100,000원을 충전합니다. 아직 쓴 돈이 아닙니다.")
        notice("푸른장터 100,000원 충전 완료", expect: "충전")
        remaining("500,000원")
        notice("푸른장터 반찬가게에서 20,000원 결제", expect: "실제 부담 18,000원")
        say("20,000원을 썼지만 실제로 낸 돈은 18,000원입니다.")
        remaining("482,000원")
        say("50,000원을 더 충전했다가 취소합니다.")
        notice("푸른장터 50,000원 충전 완료", expect: "충전")
        notice("푸른장터 50,000원 충전 취소 완료", expect: "50,000원 뺌")
        remaining("482,000원")
        let row = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "푸른장터", "80,000원")).firstMatch
        for _ in 0..<5 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
        log("check", "상품권 잔액", "80,000원", row.exists ? "80,000원" : "안 보임")
        if !row.exists { different.append("07 상품권 잔액 80,000원 안 보임") }
        say("상품권 잔액은 100,000 - 20,000 = 80,000원입니다.", 4)
    }

    func test08Over() {
        scene("08", "쓸 수 있는 돈을 넘겼을 때", feed: ["한빛\n가전매장에서 530,000원 결제했어요"])
        remaining("500,000원")
        say("남은 돈보다 큰 530,000원 결제 알림이 옵니다.")
        island("돼지 표정과 금액만 보고 넘긴 것을 알 수 있는지 봐 주세요.")
        app.activate()
        remaining("-30,000원")
        say("넘긴 뒤의 홈 화면입니다. 충분히 눈에 띄는지 봐 주세요.", 4)
    }

    func test09Mistake() {
        scene("09", "잘못 적은 거래 고치고 지우기")
        press(app.buttons["addEntry"], "거래 추가")
        write("50000", in: "amount"); write("분식집", in: "merchant")
        press(app.buttons["save"], "저장")
        say("5,000원을 50,000원으로 잘못 적었습니다.")
        remaining("450,000원")
        tab("내역"); pressRow("분식집")
        write("5000", in: "amount", clear: true)
        press(app.buttons["save"], "저장")
        remaining("495,000원")
        tab("내역"); pressRow("분식집")
        press("거래 지우기")
        say("지우기 전에 한 번 더 묻습니다.")
        press("지우기")
        remaining("500,000원")
    }

    func test10Manage() {
        scene("10", "찾기, 분류별 예산, 예외 규칙")
        tab("내역")
        let search = app.searchFields.firstMatch
        for _ in 0..<2 where !search.exists { app.swipeDown() }
        press(search, "찾기")
        type("영화관\n", into: search)
        say("가게 이름으로 찾습니다.", 3)
        tab("계획"); pressRow("식비")
        say("분류마다 쓸 수 있는 돈을 비율이나 금액으로 정합니다.", 4)
        press("취소")
        tab("설정"); press("예외 규칙"); press("규칙 추가")
        write("모임", in: "상대방이나 단어 (비워도 됨)")
        press("저장")
        say("‘모임’이 들어간 거래는 합계에서 빼는 규칙입니다.")
        notice("한빛 모임총무 50,000원 송금했어요", expect: "예외 규칙")
        remaining("500,000원")
    }

    func test11Safety() {
        scene("11", "백업, 앱 잠금, 만료 안내")
        tab("설정"); press("백업 파일 만들기")
        // 파일 화면은 다른 프로그램이 그려서, 뜨는 동안 물어보면 답이 없다. 넉넉히 기다리기만 한다.
        Thread.sleep(forTimeInterval: 90)
        say("저장할 곳을 고르는 아이폰 화면입니다.", 5)
        launch(["-reset", "-demo", "-late-lock"])
        XCTAssertTrue(app.staticTexts["가계부가 잠겨 있습니다"].waitForExistence(timeout: 60))
        say("앱 잠금을 켜면 이 화면이 먼저 나옵니다. Face ID는 가상 아이폰에서 보여 줄 수 없습니다.", 5)
        launch(["-reset", "-demo", "-expiring"])
        say("7일 만료가 가까우면 홈에 안내가 나옵니다.", 4)
        tab("설정"); app.swipeUp(); press("자동 기록 켜는 법")
        say("단축어를 만드는 안내입니다. 따라 할 수 있을지 봐 주세요.", 5)
        app.swipeUp(velocity: .slow)
        say("앱마다 한 번씩 해야 합니다.", 4)
    }

    func test12Reminder() {
        scene("12", "만료 알림 켜기", ["-reset", "-demo", "-expiring"])
        tab("설정"); app.swipeUp()
        press("만료 알림 켜기")
        let alert = home.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 240), "알림 허용 창이 뜨지 않음")
        say("아이폰이 알림을 허용할지 묻습니다.")
        press(alert.buttons.element(boundBy: 1), "허용")
        // 예약하는 동안은 묻지 않고, 앱이 결과를 알려 줄 때까지 기다린다.
        Thread.sleep(forTimeInterval: 90)
        let next = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "다음 알림")).firstMatch
        if answers({ next.exists }) {
            log("check", "다음 알림", "시각이 나옴", next.label)
            say("예약한 시각이 보입니다.", 4)
            return
        }
        log("check", "다음 알림", "시각이 나옴", "안 나옴")
        different.append("12 다음 알림 안 나옴")
        say("가상 아이폰이 예약을 받아 주지 않았습니다. 앱을 껐다 켜 봅니다.", 4)
        launch(["-demo", "-expiring"])
        tab("설정"); app.swipeUp()
        Thread.sleep(forTimeInterval: 20)
        log("check", "다시 켠 뒤 다음 알림", "시각이 나옴", answers({ next.exists }) ? next.label : "안 나옴")
        say("앱을 다시 켠 뒤의 화면입니다.", 4)
    }
}
