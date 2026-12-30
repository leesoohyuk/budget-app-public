import XCTest
@testable import Budget

/// 떼어 둘 돈을 정하면 하루와 1주일에 쓸 돈이 저절로 계산되는지 본다.
final class AllowanceTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()

    private func day(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    /// 11월은 30일이다. 수입 90만, 떼어 둘 돈 30만이면 하루 2만 원.
    private func data(_ spent: [(Int, Int)] = [], daily: Int = 0, weekly: Int = 0) -> LedgerData {
        var data = LedgerData.starter()
        data.incomes = [PlanItem(name: "용돈", amount: 900_000, day: 1, start: day(1, 1))]
        data.settings.savings = 300_000
        data.settings.dailyBudget = daily
        data.settings.weeklyBudget = weekly
        data.entries = spent.map { LedgerEntry(date: day(11, $0.0), kind: .expense, amount: $0.1, merchant: "가게") }
        return data
    }

    private func summary(_ data: LedgerData, _ date: Date) -> BudgetSummary {
        BudgetEngine(data: data, calendar: calendar).summary(at: date)
    }

    func testWeekStartsOnMonday() {
        let engine = BudgetEngine(data: LedgerData(), calendar: calendar)
        for date in [2, 5, 8] { XCTAssertEqual(engine.week(containing: day(11, date)).start, day(11, 2, 0), "\(date)일") }
        XCTAssertEqual(engine.week(containing: day(11, 9)).start, day(11, 9, 0))
    }

    func testAllowanceFollowsSavings() {
        // 11월 2일은 월요일이고 29일 남았다.
        var plan = data()
        var now = summary(plan, day(11, 2))
        XCTAssertEqual(now.dailyAllowance, 600_000 / 29)
        XCTAssertEqual(now.weeklyAllowance, 600_000 * 7 / 29)
        plan.settings.savings = 0
        now = summary(plan, day(11, 2))
        XCTAssertEqual(now.dailyAllowance, 900_000 / 29, "덜 떼어 두면 하루에 쓸 돈이 늘어난다")
    }

    func testSpendingDoesNotMoveTodaysGoal() {
        let before = summary(data(), day(11, 1)), after = summary(data([(1, 5_000)]), day(11, 1))
        XCTAssertEqual(before.dailyAllowance, 20_000)
        XCTAssertEqual(after.dailyAllowance, 20_000)
        XCTAssertEqual(after.dailyLeft, 15_000)
        XCTAssertEqual(after.weeklyLeft, 15_000, "일요일이라 이번 주는 오늘뿐이다")
        XCTAssertEqual(summary(data([(1, 26_000)]), day(11, 1)).dailyLeft, -6_000)
        // 어제 아낀 돈은 남은 날에 고르게 나뉜다.
        XCTAssertEqual(summary(data([(1, 5_000)]), day(11, 2)).dailyAllowance, 595_000 / 29)
    }

    func testOverspendingEarlyInWeekShrinksRestOfWeek() {
        // 월요일에 12만 원을 쓰면 이번 주 남은 돈을 6일로 나눈다.
        let tuesday = summary(data([(2, 120_000)]), day(11, 3))
        let left = 600_000 * 7 / 29 - 120_000
        XCTAssertEqual(tuesday.weeklyLeft, left)
        XCTAssertEqual(tuesday.dailyAllowance, left / 6)
        // 다 썼으면 오늘 0원이다.
        XCTAssertEqual(summary(data([(2, 200_000)]), day(11, 3)).dailyAllowance, 0)
    }

    func testLimitsOnlyTighten() {
        XCTAssertEqual(summary(data(daily: 10_000), day(11, 1)).dailyAllowance, 10_000)
        XCTAssertEqual(summary(data(daily: 50_000), day(11, 1)).dailyAllowance, 20_000, "계산보다 큰 한도는 아무 일도 하지 않는다")
        let weekly = summary(data(weekly: 70_000), day(11, 2))
        XCTAssertEqual(weekly.weeklyAllowance, 70_000)
        XCTAssertEqual(weekly.dailyAllowance, 10_000, "1주일 한도를 정하면 하루에 쓸 돈도 줄어든다")
    }

    func testLimitsWorkWithoutIncome() {
        var plan = data(daily: 10_000, weekly: 30_000)
        plan.incomes = []; plan.settings.savings = 0
        plan.entries = [LedgerEntry(date: day(11, 4), kind: .expense, amount: 4_000, merchant: "가게")]
        let now = summary(plan, day(11, 4))
        XCTAssertEqual(now.dailyLeft, 30_000 / 5 - 4_000)
        XCTAssertEqual(now.weeklyLeft, 26_000)
        plan.settings.dailyBudget = 0; plan.settings.weeklyBudget = 0
        XCTAssertNil(summary(plan, day(11, 4)).dailyLeft)
        XCTAssertNil(summary(plan, day(11, 4)).weeklyLeft)
    }

    func testWeekAcrossTwoMonths() {
        // 11월 30일은 월요일, 12월 1일은 화요일이다.
        var plan = data(weekly: 50_000)
        plan.entries = [LedgerEntry(date: day(11, 30), kind: .expense, amount: 30_000, merchant: "가게")]
        let now = summary(plan, day(12, 1))
        XCTAssertEqual(now.weeklyLeft, 20_000, "한도는 지난달에 속한 월요일에 쓴 돈도 센다")
        plan.settings.weeklyBudget = 0
        XCTAssertEqual(summary(plan, day(12, 1)).weeklyLeft, 600_000 * 6 / 31, "자동 계산은 이번 달 돈만 나눈다")
    }

    func testFixedAndTransferDoNotUseAllowance() {
        var plan = data()
        plan.fixed = [PlanItem(name: "월세", amount: 300_000, day: 1, start: day(1, 1))]
        var rent = LedgerEntry(date: day(11, 1), kind: .expense, amount: 300_000, merchant: "집주인")
        rent.planID = plan.fixed[0].id
        plan.entries = [rent, LedgerEntry(date: day(11, 1), kind: .transfer, amount: 50_000, merchant: "")]
        XCTAssertEqual(summary(plan, day(11, 1)).dailyLeft, 10_000)
    }

    func testOldSettingsFileStillOpens() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: LedgerFile.encode(data(weekly: 5))) as? [String: Any])
        var settings = try XCTUnwrap(json["settings"] as? [String: Any])
        XCTAssertEqual(settings.removeValue(forKey: "weeklyBudget") as? Int, 5)
        json["settings"] = settings
        XCTAssertEqual(try LedgerFile.decode(JSONSerialization.data(withJSONObject: json)).settings.weeklyBudget, 0)
    }
}
