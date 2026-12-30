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

    /// 한 앱에 매달 넣는 통장과 평소 통장이 함께 있다. 제목에 통장 이름과 끝번호가 온다.
    func testTwoAccountsInOneApp() {
        let app = "com.example.bank", dating = data.accounts.last!.id, daily = data.accounts[1].id
        data.accounts[data.accounts.count - 1].keywords = "1234"
        data.accounts[1].keywords = "5678"
        data.toggle(app: app, dating)
        data.toggle(app: app, daily)
        XCTAssertTrue(data.newApps.isEmpty)
        func notice(_ text: String) -> AutoResult {
            now += 1_800
            return data.receive(text, app: app, at: now)
        }
        _ = notice("데이트 통장💜 (1234)\n출금 14,000원 | 시외버스표(BUS")
        XCTAssertEqual(data.entries.last?.accountID, dating)
        XCTAssertEqual(data.entries.last?.merchant, "시외버스표(BUS")
        XCTAssertEqual(remaining, 900_000)
        _ = notice("생활비 (5678)\n출금 6,000원 | 동네식당")
        XCTAssertEqual(data.entries.last?.accountID, daily)
        XCTAssertEqual(data.entries.last?.merchant, "동네식당")
        XCTAssertEqual(remaining, 894_000)
        // 이름은 같은데 끝번호만 있는 이자 알림.
        XCTAssertEqual(notice("오늘은 정기이자 받는 날!\n입출금통장(1234)에 23원이 입금되었어요.").status, .ignored)
        _ = notice("오늘은 정기이자 받는 날!\n입출금통장(5678)에 40원이 입금되었어요.")
        XCTAssertEqual(data.entries.last?.trade, .interest)
        XCTAssertEqual(data.entries.last?.merchant, "이자")
        XCTAssertEqual(notice("신용 소식 이번 달 분석 완료!\n내 카드 사용 패턴을 분석해드렸어요. 지금 바로 확인해보세요.").status, .ignored)
        XCTAssertTrue(data.inbox.isEmpty)

        // 구별할 말이 없으면 묻고, 고르면 그 통장의 규칙대로 한다.
        for (id, left) in [(dating, 894_040), (daily, 889_040)] {
            XCTAssertEqual(notice("출금 5,000원 | 동네빵집").status, .needsCheck)
            XCTAssertEqual(data.choices(for: data.inbox[0]), [.from(daily), .from(dating), .drop])
            data.resolve(data.inbox[0].id, as: .from(id))
            XCTAssertEqual(data.entries.last?.accountID, id)
            XCTAssertEqual(remaining, left)
            XCTAssertTrue(data.inbox.isEmpty)
        }
        data.toggle(app: app, dating); data.toggle(app: app, daily)
        XCTAssertEqual(data.newApps, [app], "모두 끊으면 다시 묻는다")
    }
}
