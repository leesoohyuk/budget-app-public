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
    /// 하루 예산을 정하지 않았으면(0원) nil.
    var dailyLeft: Int?

    var income: Int { incomes.reduce(extraIncome) { $0 + $1.amount } }
    var fixedTotal: Int { fixed.reduce(0) { $0 + $1.amount } }
    /// 자유롭게 쓸 돈.
    var free: Int { income - fixedTotal - savings }
    var remaining: Int { free - spent }
    var allocated: Int { categories.reduce(0) { $0 + ($1.budget ?? 0) } }
    var dailyText: String? {
        dailyLeft.map { $0 >= 0 ? "오늘 \(won($0)) 남음" : "오늘 \(won(-$0)) 초과" }
    }
    /// 하루 예산을 정할 때 보여주는 참고 금액.
    var suggestedDaily: Int { max(0, remaining) / max(1, daysLeft) }
}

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
        case .auto: return rule(for: entry) == nil
        }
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
            if let id = entry.planID, fixedDates[id] != nil {
                actual[id, default: 0] += signed
                continue
            }
            spent += signed
            if calendar.isDate(entry.date, inSameDayAs: now) { today += signed }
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

        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: period.end).day ?? 1
        var summary = BudgetSummary(
            period: period, incomes: statuses(data.incomes, incomeDates), fixed: statuses(data.fixed, fixedDates),
            extraIncome: extraIncome, savings: data.settings.savings, spent: spent, todaySpent: max(0, today),
            daysLeft: max(1, days), categories: [], uncategorized: uncategorized, dailyLeft: nil)
        let base = max(0, summary.free)
        summary.categories = data.categories.map { category in
            let budget: Int? = switch category.mode {
            case .none: nil
            case .percent: base * category.value / 100
            case .amount: category.value
            }
            return CategoryStatus(category: category, budget: budget, spent: byCategory[category.id] ?? 0)
        }
        if data.settings.dailyBudget > 0 {
            summary.dailyLeft = data.settings.dailyBudget - summary.todaySpent
        }
        return summary
    }

    private func dates(of items: [PlanItem], in period: Period) -> [UUID: Date] {
        var result: [UUID: Date] = [:]
        for item in items { result[item.id] = occurrence(of: item, in: period) }
        return result
    }
}
