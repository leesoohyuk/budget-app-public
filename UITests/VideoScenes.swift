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

    /// 앱을 켜 둔 채로 알림이 온 것처럼 기록한다. 단축어가 부르는 것과 같은 코드로 처리된다.
    private func notice(_ text: String, expect status: String) {
        let answer = folder.appendingPathComponent("notice.done")
        try? FileManager.default.removeItem(at: answer)
        log("notice", text.split(separator: "\n").filter { !$0.hasPrefix("@") }.joined(separator: " "))
        Thread.sleep(forTimeInterval: 1.5)
        try? Data(text.utf8).write(to: folder.appendingPathComponent("notice.txt"), options: .atomic)
        var note = ""
        for _ in 0..<240 {
            Thread.sleep(forTimeInterval: 0.25)
            note = (try? String(contentsOf: answer, encoding: .utf8)) ?? ""
            if !note.isEmpty { break }
        }
        log("result", note.isEmpty ? "답 없음" : note)
        if !note.contains(status) { different.append("\(number) ‘\(text)’ 기대 \(status) 실제 \(note)") }
        Thread.sleep(forTimeInterval: 2.5)
    }

    /// 금액 칸에 있던 값을 지우고 새로 넣는다.
    private func replace(_ text: String, in id: String) { write(text, in: id, clear: true) }

    /// 날짜에 따라 달라지는 금액은, 쓰기 전 값에서 쓴 만큼 줄었는지 본다.
    private func amount(_ id: String) -> Int {
        let element = app.staticTexts[id]
        _ = element.waitForExistence(timeout: 60)
        let digits = Int(element.label.filter(\.isNumber)) ?? 0
        return element.label.contains("초과") ? -digits : digits
    }

    private func left(_ value: Int) -> String {
        let text = abs(value).formatted(.number.locale(Locale(identifier: "ko_KR")))
        return value < 0 ? "\(text)원 초과" : "\(text)원 남음"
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
        scene("01", "처음 열고 계획 세우기", [])
        goHome()
        let icon = home.icons["가계부"].firstMatch
        // 다른 쪽에 있는 아이콘은 눌리는지 물으면 오류가 나서, 자리만 보고 넘긴다.
        XCTAssertTrue(icon.waitForExistence(timeout: 60))
        for _ in 0..<4 where !home.frame.contains(icon.frame) || icon.frame.isEmpty {
            home.swipeLeft(); Thread.sleep(forTimeInterval: 2)
        }
        say("설치하고 처음 여는 상황입니다. 기록이 하나도 없습니다.")
        press(icon, "가계부 아이콘")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 90))
        check("remaining", "0원", "남은 돈")
        tab("계획")
        say("수입, 고정 지출, 저축을 넣습니다.")
        press("수입 추가")
        write("월급", in: "planName"); write("1500000", in: "planAmount")
        press(app.buttons["savePlan"], "저장")
        press("고정 지출 추가")
        write("월세", in: "planName"); write("400000", in: "planAmount")
        press(app.buttons["savePlan"], "저장")
        press(app.buttons["goals"], "저축과 한도")
        write("200000", in: "저축")
        say("저축만 정하면 하루와 1주일에 쓸 돈이 저절로 나옵니다. 한도는 비워 둡니다.", 5)
        press("저장")
        remaining("900,000원")
        say("이번 달이 며칠 안 남은 날에 찍어서 하루에 쓸 돈이 크게 나옵니다.", 4)
        let today = amount("dailyLeft"), week = amount("weeklyLeft")
        press(app.buttons["addEntry"], "거래 추가")
        say("직접 적기입니다. 고정 지출 칸을 없앴습니다.", 3)
        write("12000", in: "amount"); write("김밥집", in: "merchant")
        say("가게 이름을 보고 분류를 ‘식비’로 골라 줍니다. 종류처럼 눌러서 바꿀 수 있습니다.", 4)
        press(app.buttons["save"], "저장")
        remaining("888,000원")
        check("dailyLeft", left(today - 12_000), "오늘")
        check("weeklyLeft", left(week - 12_000), "이번 주")
    }

    func test02Allowance() {
        scene("02", "하루·1주일에 쓸 돈 자동 계산")
        remaining("500,000원")
        say("남은 돈 500,000원을 남은 10일로 나누면 하루 50,000원입니다.", 4)
        check("dailyLeft", "50,000원 남음", "오늘")
        tab("계획"); press(app.buttons["goals"], "저축과 한도")
        say("저축을 200,000원에서 300,000원으로 늘립니다.")
        replace("300000", in: "저축")
        say("저장하기 전에 바뀔 금액을 미리 보여 줍니다.", 4)
        press("저장")
        remaining("400,000원")
        check("dailyLeft", "40,000원 남음", "오늘")
        tab("계획"); press(app.buttons["goals"], "저축과 한도")
        say("더 아끼려고 하루 한도를 30,000원으로 정합니다.")
        write("30000", in: "하루 한도")
        press("저장")
        remaining("400,000원")
        check("dailyLeft", "30,000원 남음", "오늘")
        tab("계획"); press(app.buttons["goals"], "저축과 한도")
        say("하루 한도를 지우고(0원 = 제한 없음) 1주일 한도를 70,000원으로 정합니다.")
        replace("0", in: "하루 한도"); write("70000", in: "1주일 한도")
        press("저장")
        remaining("400,000원")
        check("weeklyLeft", "70,000원 남음", "이번 주")
        say("하루에 쓸 돈도 이번 주 한도에 맞춰 줄어듭니다.", 4)
    }

    func test03Island() {
        scene("03", "결제 알림이 오면 저절로 기록하고 분류", feed: ["한빛\n동네카페에서 5,500원 결제했어요", "한빛\n편의점에서 2,300원 결제했어요"])
        remaining("500,000원")
        say("앱을 닫아 둔 채로 ‘동네카페 5,500원 결제’ 알림이 옵니다.")
        island("아일랜드의 돼지 저금통에서 동전이 나갑니다.")
        app.activate()
        remaining("494,500원")
        check("dailyLeft", "44,500원 남음", "오늘")
        island("이어서 ‘편의점 2,300원 결제’ 알림이 옵니다.")
        app.activate()
        remaining("492,200원")
        tab("내역")
        say("동네카페는 ‘카페·간식’, 편의점은 ‘식비’로 저절로 나뉘었습니다.", 5)
    }

    func test04Types() {
        scene("04", "송금, 입금, 인출, 자동이체 구별")
        remaining("500,000원")
        notice("한빛\n홍길동님에게 30,000원을 보냈어요", expect: "송금")
        remaining("470,000원")
        notice("한빛\nATM 출금 20,000원", expect: "현금 인출")
        remaining("450,000원")
        notice("한빛\n홍길동님이 10,000원을 보냈어요", expect: "받은 송금")
        remaining("460,000원")
        notice("한빛\n이자 1,200원 입금", expect: "이자")
        notice("한빛\n자동이체 출금 35,000원 도시가스", expect: "자동이체")
        remaining("426,200원")
        tab("내역")
        say("거래마다 종류가 딱지로 붙습니다. 색과 이름만 보고 구별되는지 봐 주세요.", 6)
        pressRow("도시가스")
        say("종류를 잘못 읽었으면 여기에서 바꿉니다.", 3)
        press("취소")
        press(app.buttons["골라 보기"].firstMatch, "골라 보기")
        say("분류나 종류 하나만 골라 볼 수 있습니다.", 4)
        press(app.buttons["식비"].firstMatch, "식비")
        say("식비만 보입니다.", 4)
        press("모두 보기")
    }

    func test05Ignored() {
        scene("05", "결제가 아닌 알림")
        say("돈이 움직이지 않은 알림을 차례로 보냅니다. 하나도 기록되면 안 됩니다.")
        notice("(광고) 한빛 5,000원 할인 쿠폰이 도착했어요", expect: "기록 안 함")
        notice("한빛 카드 한도가 3,000,000원으로 변경됐어요", expect: "기록 안 함")
        notice("한빛 30,000원 송금 요청이 왔어요", expect: "기록 안 함")
        notice("한빛 잔액 부족으로 9,900원 결제에 실패했어요", expect: "기록 안 함")
        remaining("500,000원")
        say("이번에는 진짜 결제 뒤에 광고가 붙은 알림입니다.")
        notice("한빛 동네서점 12,000원 결제 완료! 다음에 결제하면 3,000원 할인", expect: "기록함")
        remaining("488,000원")
    }

    func test06Duplicate() {
        scene("06", "같은 결제를 두 앱이 알릴 때")
        remaining("500,000원")
        notice("한빛 동네카페에서 5,500원 결제했어요", expect: "기록함")
        notice("예시카드 동네카페 5,500원 승인", expect: "같은 결제")
        remaining("494,500원")
        say("두 번째는 세지 않고 확인함에 넣어 둡니다.")
        tab("확인함"); pressRow("같은 결제일")
        say("설명만 보고 무엇을 눌러야 할지 알 수 있는지 봐 주세요.", 4)
        press("같은 결제예요")
        remaining("494,500원")
    }

    func test07Refund() {
        scene("07", "결제 취소와 부분 취소")
        remaining("500,000원")
        notice("한빛 서점에서 20,000원 결제했어요", expect: "기록함")
        remaining("480,000원")
        notice("한빛 서점 20,000원 결제취소", expect: "되돌림")
        remaining("500,000원")
        say("이번에는 30,000원 중 10,000원만 취소합니다. 이제 저절로 처리합니다.")
        notice("한빛 신발가게에서 30,000원 결제했어요", expect: "기록함")
        notice("한빛 신발가게 10,000원 부분취소", expect: "일부만 되돌림")
        remaining("480,000원")
        tab("내역")
        say("‘결제’와 ‘결제 취소’가 따로 보입니다.", 5)
    }

    func test08Unread() {
        scene("08", "읽지 못한 알림 직접 고치기")
        remaining("500,000원")
        notice("다라뱅크 해외결제 USD 12.00 승인", expect: "확인")
        remaining("500,000원")
        tab("확인함"); pressRow("읽지 못한")
        say("달러라서 원화 금액을 모릅니다.")
        press("직접 고쳐서 기록")
        write("17000", in: "amount"); write("해외쇼핑몰", in: "merchant")
        press(app.buttons["save"], "저장")
        remaining("483,000원")
    }

    func test09Category() {
        scene("09", "분류를 가르치기")
        remaining("500,000원")
        notice("한빛 별빛상회에서 8,000원 결제했어요", expect: "기록함")
        tab("내역")
        say("이름만으로 알 수 없는 가게는 ‘미분류’로 둡니다.")
        pressRow("별빛상회")
        press(app.buttons.matching(NSPredicate(format: "identifier == %@ OR label BEGINSWITH %@", "category", "분류, ")).firstMatch, "분류")
        say("분류를 누르면 목록이 나옵니다.", 3)
        press(app.buttons["쇼핑"].firstMatch, "쇼핑")
        press(app.buttons["save"], "저장")
        say("한 번 고르면 다음부터 기억합니다. 이번에는 다른 지점에서 결제합니다.")
        notice("한빛 별빛상회 역삼점에서 9,000원 결제했어요", expect: "쇼핑")
        remaining("483,000원")
        tab("계획"); pressRow("식비")
        say("분류에 단어를 적어 둘 수도 있습니다. ‘돌담’이 들어가면 식비로 넣습니다.")
        write("돌담", in: "categoryWords")
        press("저장")
        notice("한빛 돌담에서 6,000원 결제했어요", expect: "식비")
        remaining("477,000원")
        app.swipeUp(velocity: .slow)
        say("홈의 분류별 금액에 바로 들어갑니다.", 4)
    }

    func test10Bulk() {
        scene("10", "여러 거래를 골라 한꺼번에 고치기")
        remaining("500,000원")
        tab("내역"); press("선택")
        pressRow("마트"); pressRow("영화관")
        say("자동이든 직접 적은 것이든 원하는 만큼 고릅니다.")
        press("모두 선택")
        say("보이는 거래를 모두 고를 수도 있습니다. 아래에서 무엇을 바꿀지 정합니다.", 4)
        press(app.buttons["분류"].firstMatch, "분류")
        press(app.buttons["쇼핑"].firstMatch, "쇼핑")
        press("바꾸기")
        let done = app.alerts.buttons["확인"]
        XCTAssertTrue(done.waitForExistence(timeout: 60))
        say("입금과 이동에는 분류가 없어서 그대로 두었다고 알려 줍니다.", 4)
        press(done, "확인")
        say("나머지는 모두 ‘쇼핑’이 되었습니다.", 4)
        press("선택"); pressRow("교통카드"); pressRow("마트")
        press(app.buttons["종류"].firstMatch, "종류")
        say("종류, 통장, 합계에 넣을지도 한꺼번에 바꿉니다.", 4)
        press(app.buttons["내 통장 이동"].firstMatch, "내 통장 이동")
        press("바꾸기")
        remaining("750,000원")
        say("두 거래(180,000원과 70,000원)를 이동으로 바꿔서 쓴 돈에서 빠졌습니다.", 4)
        tab("내역"); press("선택"); press("모두 선택")
        press(app.buttons["지우기"].firstMatch, "지우기")
        say("지우기 전에는 한 번 더 묻습니다.", 3)
        press(app.buttons["8개 지우기"].firstMatch, "8개 지우기")
        remaining("800,000원")
    }

    func test11Mistake() {
        scene("11", "잘못 적은 거래 고치고 지우기")
        press(app.buttons["addEntry"], "거래 추가")
        write("50000", in: "amount"); write("분식집", in: "merchant")
        press(app.buttons["save"], "저장")
        say("5,000원을 50,000원으로 잘못 적었습니다.")
        remaining("450,000원")
        tab("내역"); pressRow("분식집")
        replace("5000", in: "amount")
        press(app.buttons["save"], "저장")
        remaining("495,000원")
        tab("내역"); pressRow("분식집")
        press("거래 지우기")
        say("지우기 전에 한 번 더 묻습니다.")
        press("지우기")
        remaining("500,000원")
    }

    func test12Voucher() {
        scene("12", "충전식 상품권")
        remaining("500,000원")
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
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
        log("check", "상품권 잔액", "80,000원", row.exists ? "80,000원" : "안 보임")
        if !row.exists { different.append("12 상품권 잔액 80,000원 안 보임") }
        say("상품권 잔액은 100,000 - 20,000 = 80,000원입니다.", 4)
    }

    func test13Over() {
        scene("13", "쓸 수 있는 돈을 넘겼을 때", feed: ["한빛\n가전매장에서 530,000원 결제했어요"])
        remaining("500,000원")
        say("남은 돈보다 큰 530,000원 결제 알림이 옵니다.")
        island("돼지 표정과 금액만 보고 넘긴 것을 알 수 있는지 봐 주세요.")
        app.activate()
        remaining("-30,000원")
        check("dailyLeft", "480,000원 초과", "오늘")
        say("넘긴 뒤의 홈 화면입니다. 충분히 눈에 띄는지 봐 주세요.", 4)
    }

    func test14Manage() {
        scene("14", "찾기와 예외 규칙")
        tab("내역")
        let search = app.searchFields.firstMatch
        for _ in 0..<2 where !search.exists { app.swipeDown() }
        press(search, "찾기")
        type("영화관\n", into: search)
        say("가게 이름으로 찾습니다.", 3)
        tab("설정"); press("예외 규칙"); press("규칙 추가")
        write("모임", in: "상대방이나 단어 (비워도 됨)")
        press("저장")
        say("‘모임’이 들어간 거래는 합계에서 빼는 규칙입니다.")
        notice("한빛 모임총무 50,000원 송금했어요", expect: "예외 규칙")
        remaining("500,000원")
    }

    func test15Safety() {
        scene("15", "백업, 앱 잠금, 만료 안내")
        tab("설정"); press("백업 파일 만들기")
        // 파일 화면은 다른 프로그램이 그려서, 뜨는 동안 물어보면 답이 없다. 넉넉히 기다리기만 한다.
        Thread.sleep(forTimeInterval: 90)
        say("저장할 곳을 고르는 아이폰 화면입니다.", 5)
        launch(["-reset", "-demo", "-late-lock"])
        XCTAssertTrue(app.staticTexts["가계부가 잠겨 있습니다"].waitForExistence(timeout: 60))
        say("앱 잠금을 켜면 이 화면이 먼저 나옵니다. Face ID는 가상 아이폰에서 보여 줄 수 없습니다.", 5)
        launch(["-reset", "-demo", "-expiring"])
        say("7일 만료가 가까우면 홈에 안내가 나옵니다.", 4)
        tab("설정"); app.swipeUp(); pressRow("단축어 설정")
        say("단축어를 만드는 안내입니다. 따라 할 수 있을지 봐 주세요.", 5)
        app.swipeUp(velocity: .slow)
        say("앱마다 한 번씩 해야 합니다.", 4)
    }

    func test16Reminder() {
        scene("16", "만료 알림 켜기", ["-reset", "-demo", "-expiring"])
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
        different.append("16 다음 알림 안 나옴")
        say("가상 아이폰이 예약을 받아 주지 않았습니다. 앱을 껐다 켜 봅니다.", 4)
        launch(["-demo", "-expiring"])
        tab("설정"); app.swipeUp()
        Thread.sleep(forTimeInterval: 20)
        log("check", "다시 켠 뒤 다음 알림", "시각이 나옴", answers({ next.exists }) ? next.label : "안 나옴")
        say("앱을 다시 켠 뒤의 화면입니다.", 4)
    }

    // MARK: 바뀐 부분만 담는 짧은 영상 (위 장면과 함께 돌리지 않는다)

    /// 지우기를 누르고, 바로 옆에 뜬 확인 창을 보여준다. sure 이면 확인을 누르고 아니면 바깥을 눌러 닫는다.
    private func ask(_ name: String, then confirm: String, _ note: String, sure: Bool) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 60), "\(name) 없음")
        for _ in 0..<6 where !button.isHittable { app.swipeUp(velocity: .slow); log("scroll") }
        // 확인 창의 버튼과 이름이 같을 수 있어, 누르기 전에 자리를 재고 그 자리에 있지 않은 것을 고른다.
        let from = button.frame
        press(button, name)
        let same = app.buttons.matching(NSPredicate(format: "label == %@", confirm))
        var shown: CGRect?
        for _ in 0..<40 where shown == nil {
            Thread.sleep(forTimeInterval: 0.5)
            shown = same.allElementsBoundByIndex.map(\.frame).first { !$0.isEmpty && abs($0.midY - from.midY) > 5 }
        }
        say(note, 4)
        guard let shown else { return XCTFail("\(name): 확인 창이 뜨지 않음") }
        if sure {
            // 화면을 밀면 창이 닫히므로 찾아 둔 자리를 바로 누른다.
            log("aim", "\(Int(shown.midX))", "\(Int(shown.midY))", confirm)
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: shown.midX, dy: shown.midY)).tap()
            log("tap", "\(Int(shown.midX))", "\(Int(shown.midY))", confirm)
            Thread.sleep(forTimeInterval: 1)
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
            Thread.sleep(forTimeInterval: 1.5)
        }
    }

    func test21Delete() {
        scene("01", "지우기 창을 버튼 바로 위에, 양옆에 맞춰서")
        tab("내역"); pressRow("교통카드")
        ask("거래 지우기", then: "지우기", "누른 버튼 바로 위에 뜨고, 꼬리가 가운데에 있습니다.", sure: true)
        remaining("570,000원")
        tab("내역"); press("선택"); press("모두 선택")
        ask("지우기", then: "7개 지우기", "여러 개를 지울 때도 양옆에 맞춥니다.", sure: true)
        remaining("800,000원")
    }

    func test22Others() {
        scene("02", "다른 확인 창도 모두 같게", ["-reset", "-demo", "-restore"])
        tab("계획"); pressRow("통신비")
        ask("지우기", then: "지우기", "고정 지출과 수입 지우기입니다.", sure: true)
        remaining("600,000원")
        tab("계획"); pressRow("식비")
        ask("분류 지우기", then: "지우기", "분류 지우기입니다. 바깥을 누르면 지우지 않고 닫힙니다.", sure: false)
        press("취소")
        tab("설정"); press("카드·통장"); pressRow("현금")
        ask("지우기", then: "지우기", "카드와 통장 지우기입니다.", sure: false)
        press("닫기")
        remaining("600,000원")
    }

    func test23Below() {
        scene("03", "위에 자리가 없을 때만 아래로", ["-reset", "-demo", "-restore", "-no-room-above"])
        tab("설정")
        ask("백업에서 복원", then: "바꾸기", "위쪽 자리가 모자란 상황을 일부러 만들었습니다. 이때만 아래에 뜹니다.", sure: false)
    }

    func test24Setup() {
        scene("04", "단축어 설정과 앱 연결", ["-reset", "-demo", "-new-app"])
        say("처음 보는 앱이 결제 알림을 보내면 홈에서 한 번만 묻습니다.", 4)
        pressRow("새 앱 1개")
        say("단축어 하나로 여러 앱의 알림을 받고, 어느 카드·통장인지는 여기서 고릅니다.", 5)
        pressRow("com.example.hanbit")
        press("다라뱅크")
        say("연결했습니다. 이제 이 앱의 알림은 모두 다라뱅크로 기록합니다.", 4)
        notice("@com.example.hanbit\n동네책방에서 7,000원 결제했어요", expect: "기록함")
        tab("내역")
        say("알림 글에 은행 이름이 없어도 다라뱅크로 기록했습니다.", 4)
    }

    /// 단축어 앱을 한국어로 미리 켜서 첫 안내와 준비를 마친다.
    private func warmShortcuts() -> XCUIApplication {
        let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
        shortcuts.launchArguments = ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        shortcuts.launch()
        if shortcuts.buttons["계속"].waitForExistence(timeout: 40) { shortcuts.buttons["계속"].tap() }
        Thread.sleep(forTimeInterval: 60)
        return shortcuts
    }

    func test25Install() {
        let shortcuts = warmShortcuts()
        scene("05", "버튼 하나로 단축어 받기")
        tab("설정")
        for _ in 0..<4 where !app.buttons["단축어 설정"].exists { app.swipeUp(velocity: .slow); log("scroll") }
        pressRow("단축어 설정")
        let button = app.buttons.matching(NSPredicate(format: "label == %@", "단축어 설정")).allElementsBoundByIndex
            .first { $0.frame.width > 200 }
        guard let button else { return XCTFail("단축어 설정 버튼 없음") }
        press(button, "단축어 설정")
        // 메뉴의 내용을 물어보면 가상 아이폰이 몇 분씩 답하지 않는다. 늘 같은 자리에 뜨므로 자리로 누른다.
        Thread.sleep(forTimeInterval: 20)
        say("받을 앱을 고르는 메뉴입니다. 단축어를 누릅니다.", 8)
        for _ in 0..<3 where shortcuts.state != .runningForeground {
            log("aim", "77", "750", "단축어")
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.175, dy: 0.785)).tap()
            log("tap", "77", "750", "단축어")
            _ = shortcuts.wait(for: .runningForeground, timeout: 240)
        }
        let add = shortcuts.buttons["단축어 추가"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 60), "단축어 추가 없음")
        say("단축어 앱이 열리고 이 단축어를 추가할지 묻습니다.", 4)
        press(add, "단축어 추가")
        Thread.sleep(forTimeInterval: 5)
        // 추가 화면이 앞에 남아 있으면 닫는다. 단축어는 이미 들어가 뒤에 열려 있다.
        for _ in 0..<3 where add.exists {
            say("추가됐는데 이 화면이 남아 있으면 ‘취소’로 닫습니다.", 3)
            press(shortcuts.buttons["취소"].firstMatch, "취소")
        }
        let edit = shortcuts.buttons.matching(NSPredicate(format: "label IN {'편집기', '편집'}")).firstMatch
        if edit.waitForExistence(timeout: 8) { press(edit, "편집") }
        say("동작과 알림 자동화는 이미 들어 있습니다. 흐린 글씨 ‘앱’만 고르면 됩니다.", 5)
        press(shortcuts.buttons["enum"].firstMatch, "앱")
        func row(_ name: String) -> XCUIElement {
            shortcuts.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND elementType IN {9, 48, 75}", name)).firstMatch
        }
        press(row("가계부"), "가계부")
        say("결제 알림을 보내는 앱을 고릅니다. 가상 아이폰에는 은행 앱이 없어 가계부를 대신 골랐습니다.", 5)
        press(shortcuts.buttons["_array_add_"].firstMatch, "+")
        press(row("미리 알림"), "미리 알림")
        say("+를 누르면 앱을 더 넣을 수 있습니다.", 4)
        press(shortcuts.buttons["확장"].firstMatch, "화살표")
        let toggle = shortcuts.switches.firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 20), "토글 없음")
        let frame = toggle.frame
        log("aim", "\(Int(frame.minX + frame.width * 0.9))", "\(Int(frame.midY))", "토글")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        log("tap", "\(Int(frame.minX + frame.width * 0.9))", "\(Int(frame.midY))", "토글")
        say("‘알림을 수신할 때’ 옆의 화살표를 누르고 토글을 켭니다.", 5)
        XCTAssertFalse(shortcuts.staticTexts["자동화가 꺼져 있음"].exists, "자동화가 꺼져 있음")
        press(shortcuts.buttons["재생"].firstMatch, "실행")
        for _ in 0..<2 {
            let yes = home.buttons.matching(NSPredicate(format: "label IN {'허용', '항상 허용', '확인', '완료', 'Allow', 'Always Allow', 'OK', 'Done'}")).firstMatch
            guard yes.waitForExistence(timeout: 25), yes.isHittable else { break }
            press(yes, yes.label)
        }
        say("오른쪽 아래 실행을 한 번 누르고, 위에 뜨는 창에서 허용(Allow)을 누릅니다. 설정은 여기까지입니다.", 5)
    }

    /// 맥(run-test.sh)이 이 파일을 보고 가계부 앱의 알림을 가상 아이폰에 보낸다.
    private func sendNotice() {
        let payload = #"{"aps":{"alert":{"title":"한빛","body":"동네책방에서 7,000원 결제했어요"},"sound":"default"}}"#
        XCTAssertNoThrow(try Data(payload.utf8).write(to: URL(fileURLWithPath: "/tmp/budget-push.json"), options: .atomic))
    }

    func test26Automatic() {
        scene("06", "알림이 오면 저절로 기록", ["-reset", "-demo", "-ask-notice"])
        let allow = home.alerts.buttons.matching(NSPredicate(format: "label IN {'Allow', '허용'}")).firstMatch
        if allow.waitForExistence(timeout: 60) { allow.tap() }
        Thread.sleep(forTimeInterval: 5)
        XCUIDevice.shared.press(.home)
        say("홈 화면에서 결제 알림을 기다립니다. ‘동네책방에서 7,000원 결제했어요’가 옵니다.", 4)
        sendNotice()
        for _ in 0..<12 {
            Thread.sleep(forTimeInterval: 3)
            let yes = home.buttons.matching(NSPredicate(format: "label IN {'Allow', '허용'}")).firstMatch
            if yes.exists, yes.isHittable { press(yes, "허용") }
        }
        home.icons["가계부"].firstMatch.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 90))
        tab("내역")
        let found = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '동네책방'")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 20), "기록되지 않음")
        say("앱을 열지 않았는데 단축어가 알림을 받아 가계부에 기록했습니다.", 5)
    }
}
