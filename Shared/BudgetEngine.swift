import Foundation

/// 한 달. start 는 포함하고 end 는 포함하지 않는다.
struct Period: Equatable {
    var start: Date
    var end: Date
    func contains(_ date: Date) -> Bool { date >= start && date < end }
}

struct PlanStatus: Identifiable {
    var item: PlanItem
    var date: Date
    /// 실제 거래가 연결됐으면 그 금액, 아직이면 nil.
    var actual: Int?
    var id: UUID { item.id }
    var amount: Int { actual ?? item.amount }
}

struct CategoryStatus: Identifiable {
    var category: SpendCategory
    var budget: Int?
    var spent: Int
    var id: UUID { category.id }
}

struct BudgetSummary {
    var period: Period
    var incomes: [PlanStatus]
    var fixed: [PlanStatus]
    var extraIncome: Int
    var savings: Int
    var spent: Int
    var todaySpent: Int
    /// 오늘을 포함해 남은 날.
    var daysLeft: Int
    var categories: [CategoryStatus]
    var uncategorized: Int
    var weekSpent = 0
    /// 오늘과 이번 주에 쓸 수 있는 돈. 남은 돈을 남은 날로 나눈 값이고, 직접 정한 한도가 더 작으면 한도를 따른다.
    /// 수입도 한도도 없으면 계산할 수 없어 nil.
    var dailyAllowance: Int?
    var weeklyAllowance: Int?
    var dailyLeft: Int? { dailyAllowance.map { $0 - todaySpent } }
    var weeklyLeft: Int? { weeklyAllowance.map { $0 - weekSpent } }

    var income: Int { incomes.reduce(extraIncome) { $0 + $1.amount } }
    var fixedTotal: Int { fixed.reduce(0) { $0 + $1.amount } }
    /// 자유롭게 쓸 돈.
    var free: Int { income - fixedTotal - savings }
    var remaining: Int { free - spent }
    var allocated: Int { categories.reduce(0) { $0 + ($1.budget ?? 0) } }
    var dailyText: String? { dailyLeft.map { "오늘 " + leftText($0) } }
    var weeklyText: String? { weeklyLeft.map { "이번 주 " + leftText($0) } }
}

func leftText(_ left: Int) -> String { left >= 0 ? "\(won(left)) 남음" : "\(won(-left)) 초과" }

struct BudgetEngine {
    var data: LedgerData
    var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ko_KR")
        return calendar
    }()

    // MARK: 날짜

    /// 그 달에 없는 날(예: 2월 31일)은 말일로 맞춘다.
    private func date(day: Int, inMonthOf date: Date) -> Date {
        let first = calendar.dateInterval(of: .month, for: date)!.start
        let count = calendar.range(of: .day, in: .month, for: first)!.count
        return calendar.date(byAdding: .day, value: min(max(day, 1), count) - 1, to: first)!
    }

    private func month(_ offset: Int, from date: Date) -> Date {
        let first = calendar.dateInterval(of: .month, for: date)!.start
        return calendar.date(byAdding: .month, value: offset, to: first)!
    }

    func period(containing date: Date) -> Period {
        let day = data.settings.monthStartDay
        let here = self.date(day: day, inMonthOf: date)
        if date >= here {
            return Period(start: here, end: self.date(day: day, inMonthOf: month(1, from: date)))
        }
        return Period(start: self.date(day: day, inMonthOf: month(-1, from: date)), end: here)
    }

    /// 이 기간에 예정된 날짜. 이 기간에 해당하지 않으면 nil.
    func occurrence(of item: PlanItem, in period: Period) -> Date? {
        guard item.repeats else {
            return period.contains(item.start) ? calendar.startOfDay(for: item.start) : nil
        }
        guard item.start < period.end else { return nil }
        var day = date(day: item.day, inMonthOf: period.start)
        if day < period.start { day = date(day: item.day, inMonthOf: month(1, from: period.start)) }
        // 말일 맞춤 때문에 기간을 하루 넘는 경우에도 한 달에 한 번은 있게 한다.
        if day >= period.end { day = calendar.date(byAdding: .day, value: -1, to: period.end)! }
        if let end = item.end, day > end { return nil }
        return day
    }

    // MARK: 예외

    func rule(for entry: LedgerEntry) -> ExclusionRule? {
        data.rules.first { $0.matches(entry) }
    }

    func isCounted(_ entry: LedgerEntry) -> Bool {
        if entry.kind == .transfer { return false }
        switch entry.counting {
        case .include: return true
        case .exclude: return false
        // 카드값은 카드로 결제할 때 이미 셌다.
        case .auto: return entry.trade != .cardBill && rule(for: entry) == nil
        }
    }

    /// 월요일부터 일요일까지.
    func week(containing date: Date) -> Period {
        let day = calendar.startOfDay(for: date)
        let passed = (calendar.component(.weekday, from: day) + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -passed, to: day)!
        return Period(start: monday, end: calendar.date(byAdding: .day, value: 7, to: monday)!)
    }

    private func days(_ from: Date, _ to: Date) -> Int {
        max(1, calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: to).day ?? 1)
    }

    // MARK: 합계

    func summary(at now: Date) -> BudgetSummary {
        let period = period(containing: now)
        let incomeDates = dates(of: data.incomes, in: period)
        let fixedDates = dates(of: data.fixed, in: period)

        var actual: [UUID: Int] = [:]
        var extraIncome = 0, spent = 0, today = 0, uncategorized = 0
        var byCategory: [UUID: Int] = [:]
        let known = Set(data.categories.map(\.id))
        let week = week(containing: now)
        var thisWeek = 0

        // 지난달에 낸 고정 지출을 돌려받은 것은 이번 달 고정 지출과 상관없이 남은 돈을 늘린다.
        let here = Set(data.entries.filter { period.contains($0.date) }.map(\.id))
        for entry in data.entries where period.contains(entry.date) && isCounted(entry) {
            if entry.kind == .income {
                if let id = entry.planID, incomeDates[id] != nil {
                    actual[id, default: 0] += entry.amount
                } else {
                    extraIncome += entry.amount
                }
                continue
            }
            let signed = entry.kind == .refund ? -entry.amount : entry.amount
            // 고정 지출은 이미 빼 두었으므로 쓴 돈에 다시 넣지 않는다.
            if let id = entry.planID, fixedDates[id] != nil, entry.refundOf.map(here.contains) != false {
                actual[id, default: 0] += signed
                continue
            }
            spent += signed
            if calendar.isDate(entry.date, inSameDayAs: now) { today += signed }
            if week.contains(entry.date) { thisWeek += signed }
            if let id = entry.categoryID, known.contains(id) {
                byCategory[id, default: 0] += signed
            } else {
                uncategorized += signed
            }
        }

        func statuses(_ items: [PlanItem], _ dates: [UUID: Date]) -> [PlanStatus] {
            items.compactMap { item in
                dates[item.id].map { PlanStatus(item: item, date: $0, actual: actual[item.id].map { max(0, $0) }) }
            }.sorted { ($0.date, $0.item.name) < ($1.date, $1.item.name) }
        }

        var summary = BudgetSummary(
            period: period, incomes: statuses(data.incomes, incomeDates), fixed: statuses(data.fixed, fixedDates),
            extraIncome: extraIncome, savings: data.settings.savings, spent: spent, todaySpent: max(0, today),
            daysLeft: days(now, period.end), categories: [], uncategorized: uncategorized)
        let base = max(0, summary.free)
        summary.categories = data.categories.map { category in
            let budget: Int? = switch category.mode {
            case .none: nil
            case .percent: base * category.value / 100
            case .amount: category.value
            }
            return CategoryStatus(category: category, budget: budget, spent: byCategory[category.id] ?? 0)
        }
        allow(&summary, at: now, thisWeek: thisWeek, week: week, before: spentBefore(period, in: week))
        return summary
    }

    /// 한 주가 두 달에 걸치면, 지난달에 속한 날에 쓴 돈.
    private func spentBefore(_ period: Period, in week: Period) -> Int {
        guard week.start < period.start else { return 0 }
        let planned = Set(data.fixed.map(\.id))
        return data.entries.reduce(0) { sum, entry in
            guard entry.date >= week.start, entry.date < period.start, entry.kind != .income, isCounted(entry),
                  entry.planID.map(planned.contains) != true else { return sum }
            return sum + (entry.kind == .refund ? -entry.amount : entry.amount)
        }
    }

    /// 저축과 고정 지출을 뺀 나머지를 남은 날로 나눠 하루와 1주일에 쓸 돈을 정한다.
    private func allow(_ summary: inout BudgetSummary, at now: Date, thisWeek: Int, week: Period, before: Int) {
        let period = summary.period, settings = data.settings
        let planned = summary.income > 0
        summary.weekSpent = max(0, thisWeek)

        // 주가 시작할 때 남아 있던 돈을 그때부터 월말까지로 나눈다. 쓰는 동안 기준이 흔들리지 않는다.
        if planned {
            let start = max(week.start, period.start), end = min(week.end, period.end)
            summary.weeklyAllowance = max(0, summary.remaining + summary.weekSpent)
                * days(start, end) / days(start, period.end)
        }
        if settings.weeklyBudget > 0 {
            summary.weeklyAllowance = min(summary.weeklyAllowance ?? .max, settings.weeklyBudget - before)
        }

        if planned { summary.dailyAllowance = max(0, summary.remaining + summary.todaySpent) / summary.daysLeft }
        if settings.dailyBudget > 0 {
            summary.dailyAllowance = min(summary.dailyAllowance ?? .max, settings.dailyBudget)
        }
        // 이번 주에 남은 돈을 넘지 않게, 남은 요일로 나눈 값도 지킨다.
        if let left = summary.weeklyLeft {
            let share = max(0, left + summary.todaySpent) / min(days(now, week.end), summary.daysLeft)
            summary.dailyAllowance = min(summary.dailyAllowance ?? share, share)
        }
    }

    private func dates(of items: [PlanItem], in period: Period) -> [UUID: Date] {
        var result: [UUID: Date] = [:]
        for item in items { result[item.id] = occurrence(of: item, in: period) }
        return result
    }
}
