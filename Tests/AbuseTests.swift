import XCTest
@testable import Budget

/// 정해 둔 흐름이 아닌 값이 들어와도 멈추거나 가계부가 망가지지 않는지 본다. 이름과 금액은 모두 지어냈다.
final class AbuseTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()
    private let start = Date(timeIntervalSince1970: 1_797_000_000)

    /// 코드, 이모지, 제어 문자, 아주 긴 글.
    static let strange = [
        "'; DROP TABLE entries; --", "<script>alert(1)</script>", "{\"amount\": 1, \"entries\": []}", "%@ %n %s %d", "\\(amount) ${1+1} $(rm)",
        "=1+1", "@SUM(A1)", "[(.*+?^$|\\", "../../ledger.json", "null", "NaN", "🐷💸👨‍👩‍👧‍👦", "가\u{0}나\u{7}다", "\u{202E}거꾸로", "\u{200B}\u{200B}",
        "줄\n바꿈\r\n탭\t", String(repeating: "가", count: 5_000), "ㄱㄴㄷ", "\u{1100}\u{1161}\u{11A8}", "-0", "1e9", "٣٤٥", "５５００",
    ]

    /// 저장했다가 다시 열 수 있고, 계산도 끝까지 된다.
    private func check(_ data: LedgerData, _ what: String, line: UInt = #line) {
        do {
            let raw = try LedgerFile.encode(data)
            let again = try LedgerFile.decode(raw)
            XCTAssertEqual(again.entries.map(\.merchant), data.entries.map(\.merchant), what, line: line)
            XCTAssertEqual(try LedgerFile.encode(again), raw, what, line: line)
        } catch { XCTFail("다시 열 수 없음: \(what.prefix(120)) \(error)", line: line) }
        _ = BudgetEngine(data: data, calendar: calendar).summary(at: start)
        XCTAssertFalse(LedgerFile.csv(data).isEmpty, line: line)
    }

    func testStrangeTextEverywhere() {
        for text in Self.strange {
            var data = DemoData.named()
            data.accounts[0].name = text
            data.accounts[1].keywords = text + "," + text
            data.categories[0].name = text
            data.categories[1].keywords = text
            data.rules = [ExclusionRule(keyword: text)]
            data.incomes.append(PlanItem(name: text, amount: 1, day: 31, start: start))
            data.entries.append(LedgerEntry(date: start, kind: .expense, amount: 5_500, merchant: text, memo: text))
            check(data, text)
            for notice in [text, text + "에서 5,500원 결제했어요", "5,500원 결제\n" + text, "[" + text + "] 입금 5,500원"] {
                let result = data.receive(notice, account: text, app: text, at: start)
                if result.status == .recorded { XCTAssertEqual(result.amount, 5_500, text) }
                check(data, notice)
            }
        }
    }

    /// 말이 안 되는 금액은 기록하지 않거나 확인함으로 보낸다. 제멋대로 고친 금액으로 기록하면 안 된다.
    func testStrangeAmountsInNotices() {
        for amount in ["0", "-5,500", "00000", "999999999999999999999999", "9223372036854775808", "1,0,0,0", ",,,", "5.500", "1e5", "٣٤٥", "５５００", "NaN", ""] {
            var data = DemoData.named()
            let before = data.entries.count
            let result = data.receive("떡집에서 \(amount)원 결제했어요", app: "com.example.app", at: start)
            print("RESULT 금액 '\(amount)' → \(result.status) \(result.amount.map(String.init) ?? "없음")")
            if result.status == .recorded {
                XCTAssertTrue(["-5,500", "1,0,0,0"].contains(amount), "\(amount)이 \(result.amount ?? -1)원으로 기록됨")
            } else { XCTAssertEqual(data.entries.count, before) }
            check(data, amount)
        }
    }

    /// 할인되는 상품권에 한도만큼 충전하면 충전 금액이 한도를 넘을 수 있다.
    func testLargestAmountsStillSave() {
        for notice in ["999,999,999,999원 결제 떡집", "가나뱅크\n고을상품권 999,999,999,999원 출금", "고을상품권 999,999,999,999원 충전 완료",
                       "고을상품권 떡집 999,999,999,999원 결제 잔액 999,999,999,999원"] {
            var data = DemoData.named()
            for _ in 0..<3 { _ = data.receive(notice, app: "a", at: start) }
            check(data, notice)
        }
    }

    /// 낱말을 마구 섞은 알림 4,000개. 씨앗이 같아서 실패하면 그대로 다시 해 볼 수 있다.
    func testShuffledNotices() {
        struct Dice: RandomNumberGenerator {
            var state: UInt64
            mutating func next() -> UInt64 {
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return state ^ (state >> 29)
            }
        }
        let words = ["결제", "승인", "취소", "환불", "부분취소", "충전", "충전 취소", "입금", "출금", "송금", "이체", "잔액", "카드대금", "했어요", "완료", "예정", "광고",
                     "고을상품권", "가나뱅크", "다라뱅크", "떡집", "월급", "월세", "→", "\n", " ", ",", "원", "만", "천", "억", "5,500원", "10,000원", "9,000원", "99999999999원",
                     "1만 5천원", "9999999억원", "-3,000원", "₩7,000", "님이", "에서", "에게", "한도", "+", "(", "]", "*"] + Self.strange.filter { $0.count < 100 }
        var dice = Dice(state: 20_261_231)
        for round in 0..<40 {
            var data = DemoData.named()
            var now = start
            for _ in 0..<100 {
                now += Double(Int.random(in: 0...900, using: &dice))
                let text = (0..<Int.random(in: 1...9, using: &dice)).map { _ in words.randomElement(using: &dice)! }.joined(separator: Bool.random(using: &dice) ? " " : "")
                _ = data.receive(text, app: ["", "a", "b"].randomElement(using: &dice), at: now)
                // 확인함에 쌓인 것은 아무거나 고른다.
                if let item = data.inbox.randomElement(using: &dice), let choice = data.choices(for: item).randomElement(using: &dice) {
                    data.resolve(item.id, as: choice, remember: Bool.random(using: &dice))
                }
                if (try? data.validate()) == nil { return XCTFail("\(round)번째 묶음에서 저장할 수 없게 됨: \(text)") }
            }
            check(data, "섞은 알림 \(round)")
        }
    }

    /// 앱이 자르는 길이만큼 긴 글도 금방 읽는다.
    func testLongNoticesAreQuick() {
        for piece in ["가", "가 ", "1", "1,", "5,500원 ", "님이 ", "가→", "\n", "결제 ", "(", " ", "가나에서 "] {
            let text = String(String(repeating: piece, count: PaymentParser.maxLength).prefix(PaymentParser.maxLength))
            let begin = Date()
            var data = DemoData.named()
            _ = data.receive(text, app: "a", at: start)
            let time = Date().timeIntervalSince(begin)
            print("RESULT 긴 글 '\(piece)' \(time)초")
            XCTAssertLessThan(time, 3, "'\(piece)'")
        }
    }

    /// 백업 파일을 손으로 고쳤거나 받다가 끊긴 경우.
    func testDamagedBackups() throws {
        let good = try LedgerFile.encode(DemoData.named())
        let text = String(decoding: good, as: UTF8.self)
        for length in stride(from: 0, to: good.count - 2, by: max(1, good.count / 60)) {
            XCTAssertThrowsError(try LedgerFile.decode(good.prefix(length)), "\(length)바이트에서 끊긴 파일")
        }
        for (old, new) in [("\"monthStartDay\" : 1", "\"monthStartDay\" : 0"), ("\"monthStartDay\" : 1", "\"monthStartDay\" : 99"),
                           ("\"savings\" : 0", "\"savings\" : -1"), ("\"savings\" : 0", "\"savings\" : 1e30"), ("\"savings\" : 0", "\"savings\" : \"0\""),
                           ("\"entries\" :", "\"entriez\" :")] {
            let changed = text.replacingOccurrences(of: old, with: new)
            XCTAssertNotEqual(changed, text, "바꿀 곳을 못 찾음: \(old)")
            XCTAssertThrowsError(try LedgerFile.decode(Data(changed.utf8)), new)
        }
        for other in ["", "[]", "null", "0", "<html></html>", "[1,2", "\u{FEFF}"] { XCTAssertThrowsError(try LedgerFile.decode(Data(other.utf8)), other) }
    }

    /// 날짜가 아주 멀어도 계산이 멈추지 않는다.
    func testFarDates() {
        var data = DemoData.named()
        let far = [Date(timeIntervalSince1970: -60_000_000_000), Date(timeIntervalSince1970: 0), Date(timeIntervalSince1970: 200_000_000_000)]
        for date in far {
            data.entries.append(LedgerEntry(date: date, kind: .expense, amount: 1, merchant: "먼 날"))
            data.fixed.append(PlanItem(name: "먼 날", amount: 1, day: 31, start: date, end: date))
        }
        for day in 1...31 {
            data.settings.monthStartDay = day
            for date in far + [start] {
                let summary = BudgetEngine(data: data, calendar: calendar).summary(at: date)
                XCTAssertTrue(summary.period.contains(date))
                XCTAssertGreaterThan(summary.daysLeft, 0)
            }
        }
        check(data, "먼 날짜")
    }

    /// 지운 것을 가리키는 거래, 없는 항목 고르기, 같은 것 두 번 고르기.
    func testActionsOutOfOrder() {
        var data = DemoData.named()
        _ = data.receive("떡집 5,000원 결제", at: start)
        _ = data.receive("떡집 5,000원 결제", at: start)
        XCTAssertEqual(data.inbox.count, 1)
        let item = data.inbox[0]
        data.entries.removeAll()
        data.accounts.forEach { data.removeAccount($0.id) }
        data.categories.forEach { data.removeCategory($0.id) }
        data.resolve(item.id, as: .same)
        data.resolve(item.id, as: .record)
        XCTAssertTrue(data.entries.isEmpty, "이미 처리한 항목을 다시 골라도 늘어나지 않는다")
        data.resolve(UUID(), as: .charge(UUID()))
        data.fixVoucher(UUID(), to: 100, as: .spent)
        data.link(app: "a", to: UUID())
        _ = data.receive("떡집 5,000원 결제", app: "a", at: start)
        XCTAssertEqual(data.entries.count, 1, "통장과 분류가 없어도 기록한다")
        check(data, "모두 지운 뒤")
    }

    #if canImport(UIKit)
    /// 숫자칸에 글자나 코드를 붙여 넣은 경우.
    func testPastingIntoAmount() {
        for (typed, wanted) in [("5,500원", "5,500"), ("₩12,000", "12,000"), ("5500.50", "5,500"), ("12,000원 3개", "12,000"), ("abc", ""), ("<script>", ""),
                                ("-300", "300"), ("🐷", ""), ("000", ""), ("99999999999999999999", "999,999,999,999"), ("\n", ""), ("٣", "")] {
            XCTAssertEqual(AmountText.edit("", NSRange(location: 0, length: 0), typed, limit: LedgerData.maxAmount).text, wanted, typed)
        }
    }

    /// 저장하다 꺼져 반쯤 쓴 임시 파일이 옆에 남아도 원래 기록을 읽는다.
    @MainActor
    func testSaveManyTimesThenReopen() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("ledger.json")
        try Data("{\"ver".utf8).write(to: folder.appendingPathComponent("ledger.json.sb-half"))
        for number in 1...50 {
            let store = LedgerStore(url: url)
            XCTAssertNil(store.problem)
            XCTAssertEqual(store.data.entries.count, number - 1)
            store.update { $0.entries.append(LedgerEntry(date: Date(), kind: .expense, amount: number, merchant: Self.strange[number % Self.strange.count])) }
        }
        XCTAssertEqual(LedgerStore(url: url).data.entries.map(\.amount), Array(1...50))
    }
    #endif
}
