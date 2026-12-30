import XCTest
@testable import Budget

final class BudgetEngineTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()

    private func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func engine(_ data: LedgerData) -> BudgetEngine { BudgetEngine(data: data, calendar: calendar) }

    private func entry(_ kind: EntryKind, _ amount: Int, _ date: Date, _ merchant: String = "가게") -> LedgerEntry {
        LedgerEntry(date: date, kind: kind, amount: amount, merchant: merchant)
    }

    /// 계획서의 예시: 수입 150만, 고정 50만, 저축 20만.
    private func example() -> LedgerData {
        var data = LedgerData.starter()
        data.incomes = [PlanItem(name: "월급", amount: 1_500_000, day: 1, start: day(2026, 1, 1))]
        data.fixed = [PlanItem(name: "월세", amount: 500_000, day: 5, start: day(2026, 1, 1))]
        data.settings.savings = 200_000
        return data
    }

    func testPlanExample() {
        var data = example()
        for (i, percent) in [40, 15, 25, 20].enumerated() {
            data.categories[i].mode = .percent
            data.categories[i].value = percent
        }
        data.entries = [entry(.expense, 300_000, day(2026, 12, 10))]
        let summary = engine(data).summary(at: day(2026, 12, 22, 13))
        XCTAssertEqual(summary.free, 800_000)
        XCTAssertEqual(summary.remaining, 500_000)
        XCTAssertEqual(summary.daysLeft, 10)
        XCTAssertEqual(summary.categories.prefix(4).map(\.budget), [320_000, 120_000, 200_000, 160_000])
        XCTAssertEqual(summary.dailyLeft, 50_000, "한도를 정하지 않으면 남은 돈을 남은 날로 나눈다")
    }

    func testDailyBudgetDistinguishesZeroLeftFromNotSet() {
        var data = example()
        data.settings.dailyBudget = 50_000
        let now = day(2026, 12, 22, 13)
        data.entries = [entry(.expense, 5_500, now), entry(.expense, 9_000, day(2026, 12, 21, 23))]
        XCTAssertEqual(engine(data).summary(at: now).dailyLeft, 44_500)
        data.entries.append(entry(.expense, 44_500, now))
        XCTAssertEqual(engine(data).summary(at: now).dailyLeft, 0)
        data.entries.append(entry(.expense, 3_000, now))
        XCTAssertEqual(engine(data).summary(at: now).dailyLeft, -3_000)
    }

    func testFixedExpenseIsNotCountedTwice() {
        var data = example()
        var rent = entry(.expense, 520_000, day(2026, 12, 5))
        rent.planID = data.fixed[0].id
        data.entries = [rent]
        let now = day(2026, 12, 5, 12)
        var summary = engine(data).summary(at: now)
        XCTAssertEqual(summary.fixedTotal, 520_000, "예정과 다르면 실제 금액으로")
        XCTAssertEqual(summary.spent, 0)
        XCTAssertEqual(summary.todaySpent, 0)
        XCTAssertEqual(summary.remaining, 780_000)
        // 고정 지출을 지우면 그 거래는 일반 지출이 된다.
        data.removePlan(data.fixed[0].id)
        summary = engine(data).summary(at: now)
        XCTAssertEqual(summary.fixedTotal, 0)
        XCTAssertEqual(summary.spent, 520_000)
    }

    func testReceivedIncomeReplacesPlannedIncome() {
        var data = example()
        var pay = entry(.income, 1_450_000, day(2026, 12, 1))
        pay.planID = data.incomes[0].id
        data.entries = [pay, entry(.income, 30_000, day(2026, 12, 3))]
        XCTAssertEqual(engine(data).summary(at: day(2026, 12, 10)).income, 1_480_000)
    }

    func testRefundAndTransfer() {
        var data = example()
        let food = data.categories[0].id
        var buy = entry(.expense, 20_000, day(2026, 12, 2)), back = entry(.refund, 20_000, day(2026, 12, 3))
        buy.categoryID = food; back.categoryID = food
        data.entries = [buy, back, entry(.transfer, 999_000, day(2026, 12, 3))]
        let summary = engine(data).summary(at: day(2026, 12, 10))
        XCTAssertEqual(summary.spent, 0)
        XCTAssertEqual(summary.categories[0].spent, 0)
        XCTAssertEqual(summary.remaining, 800_000)
    }

    func testPeriodsNeverOverlapOrLeaveGaps() {
        for start in 1...31 {
            var data = LedgerData()
            data.settings.monthStartDay = start
            let engine = engine(data)
            var date = day(2027, 1, 1)
            var previous = engine.period(containing: date)
            for _ in 0..<800 {
                let period = engine.period(containing: date)
                XCTAssertTrue(period.contains(date), "시작일 \(start), \(date)")
                if period != previous { XCTAssertEqual(period.start, previous.end) }
                previous = period
                date = calendar.date(byAdding: .day, value: 1, to: date)!
            }
        }
    }

    func testEveryMonthHasExactlyOneOccurrence() {
        for start in 1...31 {
            var data = LedgerData()
            data.settings.monthStartDay = start
            let engine = engine(data)
            for due in 1...31 {
                let item = PlanItem(name: "", amount: 1, day: due, start: day(2026, 1, 1))
                var period = engine.period(containing: day(2027, 1, 15))
                for _ in 0..<14 {
                    guard let date = engine.occurrence(of: item, in: period) else {
                        XCTFail("시작일 \(start), 납부일 \(due), \(period.start)"); return
                    }
                    XCTAssertTrue(period.contains(date))
                    period = engine.period(containing: period.end)
                }
            }
        }
    }

    func testStartEndAndOneTimePlans() {
        let engine = engine(LedgerData())
        func on(_ item: PlanItem, _ year: Int, _ month: Int) -> Date? {
            engine.occurrence(of: item, in: engine.period(containing: day(year, month, 15)))
        }
        let limited = PlanItem(name: "", amount: 1, day: 10, start: day(2026, 3, 20), end: day(2026, 5, 9))
        XCTAssertNil(on(limited, 2026, 2))
        XCTAssertEqual(on(limited, 2026, 3), day(2026, 3, 10), "등록한 달은 날짜가 지났어도 포함")
        XCTAssertEqual(on(limited, 2026, 4), day(2026, 4, 10))
        XCTAssertNil(on(limited, 2026, 5))
        let once = PlanItem(name: "", amount: 1, day: 1, repeats: false, start: day(2026, 3, 20))
        XCTAssertNotNil(on(once, 2026, 3))
        XCTAssertNil(on(once, 2026, 4))
    }

    func testExclusionRules() {
        var data = LedgerData.starter()
        let bankA = data.accounts[0].id, bankB = data.accounts[1].id
        func made(_ kind: EntryKind, _ account: UUID?, _ name: String) -> LedgerEntry {
            var e = entry(kind, 1_000, day(2026, 12, 1), name); e.accountID = account; return e
        }
        data.rules = [ExclusionRule(accountID: bankA, direction: .incoming), ExclusionRule(keyword: "카드대금")]
        let engine = engine(data)
        XCTAssertFalse(engine.isCounted(made(.income, bankA, "친구")))
        XCTAssertTrue(engine.isCounted(made(.expense, bankA, "가게")))
        XCTAssertTrue(engine.isCounted(made(.income, bankB, "친구")))
        XCTAssertFalse(engine.isCounted(made(.expense, nil, "12월 카드대금 출금")))
        var forced = made(.income, bankA, "친구"); forced.counting = .include
        XCTAssertTrue(engine.isCounted(forced))
        XCTAssertFalse(ExclusionRule(keyword: "  ").matches(made(.expense, bankA, "가게")), "빈 규칙은 아무것도 빼지 않음")
    }

    func testRemovingAccountAndCategoryKeepsEntries() {
        var data = LedgerData.starter()
        let account = data.accounts[0].id, category = data.categories[0].id
        var e = entry(.expense, 1_000, day(2026, 12, 1), "편의점"); e.accountID = account; e.categoryID = category
        data.entries = [e]
        data.rules = [ExclusionRule(accountID: account)]
        XCTAssertEqual(data.rememberedCategory(for: " 편의점 "), category)
        data.removeAccount(account); data.removeCategory(category)
        XCTAssertEqual(data.entries.count, 1)
        XCTAssertNil(data.entries[0].accountID)
        XCTAssertNil(data.entries[0].categoryID)
        XCTAssertTrue(data.rules.isEmpty)
        XCTAssertEqual(engine(data).summary(at: day(2026, 12, 2)).uncategorized, 1_000)
    }

    // MARK: 파일

    func testBackupRoundTripAndValidation() throws {
        var data = example()
        data.entries = [entry(.expense, 1_000, day(2026, 12, 1))]
        XCTAssertEqual(try LedgerFile.decode(LedgerFile.encode(data)), data)
        data.entries[0].amount = -1
        XCTAssertThrowsError(try LedgerFile.decode(LedgerFile.encode(data)))
        data = example(); data.version = 99
        XCTAssertThrowsError(try LedgerFile.decode(LedgerFile.encode(data)))
        XCTAssertThrowsError(try LedgerFile.decode(Data("{}".utf8)))
    }

    #if canImport(UIKit)
    func testAmountTyping() {
        var text = ""
        for digit in ["1", "0", "0", "0", "0", "0"] {
            text = AmountText.edit(text, NSRange(location: text.count, length: 0), digit, limit: 999_999_999).text
        }
        XCTAssertEqual(text, "100,000")
        func edit(_ range: NSRange, _ typed: String) -> [String] {
            let result = AmountText.edit("100,000", range, typed, limit: 999_999)
            return [result.text, String(result.cursor)]
        }
        XCTAssertEqual(edit(NSRange(location: 6, length: 1), ""), ["10,000", "6"])
        XCTAssertEqual(edit(NSRange(location: 3, length: 1), ""), ["10,000", "3"], "쉼표를 지우면 앞 숫자가 지워진다")
        XCTAssertEqual(edit(NSRange(location: 1, length: 0), "2"), ["999,999", "1"], "상한을 넘지 않는다")
        XCTAssertEqual(edit(NSRange(location: 0, length: 7), "가8만"), ["8", "1"])
    }

    @MainActor
    func testStoreRefusesUnreadableData() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = LedgerStore(url: url)
        store.update { $0.settings.savings = 5 }
        XCTAssertFalse(store.update { $0.settings.savings = LedgerData.maxAmount + 1 })
        XCTAssertEqual(LedgerStore(url: url).data.settings.savings, 5)
    }

    @MainActor
    func testRestoreKeepsLockOn() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = LedgerStore(url: url)
        let unlocked = try LedgerFile.encode(store.data)
        store.update { $0.settings.lockEnabled = true }
        try store.restore(from: unlocked)
        XCTAssertTrue(store.data.settings.lockEnabled)
    }

    #endif

    func testCSVEscaping() {
        var data = LedgerData()
        data.entries = [entry(.expense, 5_500, day(2026, 12, 1, 9), "=카페, \"본점\"")]
        let text = String(decoding: LedgerFile.csv(data, timeZone: calendar.timeZone).dropFirst(3), as: UTF8.self)
        XCTAssertTrue(text.hasSuffix("2026-12-01 09:00,결제,5500,\"'=카페, \"\"본점\"\"\",,,포함,,"), text)
    }

    #if canImport(UIKit)
    @MainActor
    func testStoreKeepsBrokenFileAndSavesAcrossLaunches() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("ledger.json")

        let store = LedgerStore(url: url)
        store.update { $0.settings.dailyBudget = 7_000 }
        XCTAssertEqual(LedgerStore(url: url).data.settings.dailyBudget, 7_000)

        let broken = Data("망가진 파일".utf8)
        try broken.write(to: url)
        let recovered = LedgerStore(url: url)
        XCTAssertNotNil(recovered.problem)
        let copy = try XCTUnwrap(FileManager.default.contentsOfDirectory(atPath: folder.path)
            .first { $0.hasPrefix("ledger-broken") })
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(copy)), broken)

        XCTAssertThrowsError(try recovered.restore(from: broken))
        try recovered.restore(from: LedgerFile.encode(example()))
        XCTAssertEqual(LedgerStore(url: url).data.incomes.count, 1)
    }
    #endif
}
