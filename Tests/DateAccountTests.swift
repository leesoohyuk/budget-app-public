import XCTest
@testable import Budget

/// 매달 넣는 데이트 통장: 넣는 돈은 고정 지출로 세고, 그 통장으로 결제한 것은 세지 않는다. 이름과 금액은 모두 지어냈다.
final class DateAccountTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()
    private var data = LedgerData.starter()
    private var now = Date()

    private func at(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
    }

    override func setUp() {
        data = DemoData.named()
        let dating = Account(name: "데이트통장")
        data.accounts.append(dating)
        data.rules = [ExclusionRule(accountID: dating.id, direction: .outgoing, action: .exclude),
                      ExclusionRule(accountID: dating.id, direction: .incoming, action: .ignore)]
        data.incomes = [PlanItem(name: "월급", amount: 1_000_000, day: 1, start: at(11, 1))]
        data.fixed = [PlanItem(name: "데이트통장", amount: 100_000, day: 10, start: at(11, 1))]
        now = at(11, 5)
    }

    /// 앱을 카드·통장에 이어 두면 그 이름이 account 로 온다.
    @discardableResult
    private func receive(_ text: String, _ account: String, after minutes: Double = 1) -> AutoResult {
        now += minutes * 60
        return data.receive(text, account: account, at: now, calendar: calendar)
    }
    private var remaining: Int { BudgetEngine(data: data, calendar: calendar).summary(at: now).remaining }

    func testMonthlyTransferIsFixedCost() {
        XCTAssertEqual(remaining, 900_000, "넣기 전부터 빠져 있다")
        for (month, order) in [(11, true), (12, false)] {
            now = at(month, 10)
            let send = { self.receive("데이트통장으로 100,000원 이체", "한빛") }
            let arrive = { self.receive("홍길동 100,000원 입금", "데이트통장") }
            if order { _ = send(); _ = arrive() } else { _ = arrive(); _ = send() }
            XCTAssertEqual(data.entries.last?.planID, data.fixed[0].id)
            XCTAssertTrue(data.inbox.isEmpty, "묻지 않는다")
            XCTAssertEqual(remaining, 900_000, "두 번 빠지지 않는다")
        }
        // 따로 더 넣은 돈은 묻고, 기록하면 쓴 돈이 된다.
        receive("데이트통장으로 30,000원 이체", "한빛", after: 1_440)
        XCTAssertEqual(data.inbox.map(\.reason), [.transfer])
        data.resolve(data.inbox[0].id, as: .record)
        XCTAssertEqual(remaining, 870_000)
    }

    func testPaymentsDoNotCount() {
        receive("동네식당에서 30,000원 결제했어요", "데이트통장")
        receive("동네식당 30,000원 결제취소", "데이트통장", after: 60)
        receive("김하늘 100,000원 입금", "데이트통장", after: 60)
        XCTAssertEqual(remaining, 900_000)
        XCTAssertTrue(data.inbox.isEmpty)
    }

    /// 다른 앱에도 이 통장을 연결해 두면 같은 결제를 두 앱이 알릴 수 있다.
    func testTwoAppsTellTheSamePayment() {
        for first in ["한빛", "데이트통장"] {
            setUp()
            let second = first == "한빛" ? "데이트통장" : "한빛"
            receive("동네식당에서 30,000원 결제했어요", first)
            receive("동네식당에서 30,000원 결제했어요", second)
            XCTAssertEqual(remaining, 900_000, first)
            XCTAssertEqual(data.entries.count, 1, first)
            receive("동네식당 30,000원 결제취소", first, after: 60)
            receive("동네식당 30,000원 결제취소", second)
            XCTAssertEqual(remaining, 900_000, first)
            XCTAssertTrue(data.inbox.isEmpty, first)
        }
        // 가게가 다르면 내 결제로 센다.
        receive("영화관에서 20,000원 결제했어요", "데이트통장", after: 60)
        receive("동네서점에서 20,000원 결제했어요", "한빛")
        if let item = data.inbox.first { data.resolve(item.id, as: .record) }
        XCTAssertEqual(remaining, 880_000)
    }
}
