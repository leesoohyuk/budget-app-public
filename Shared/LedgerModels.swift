import Foundation

enum EntryKind: String, Codable, CaseIterable, Identifiable {
    case expense, income, refund, transfer
    var id: String { rawValue }
    var title: String {
        switch self {
        case .expense: "지출"
        case .income: "수입"
        case .refund: "취소·환불"
        case .transfer: "내 통장 이동"
        }
    }
    var isIncoming: Bool { self == .income || self == .refund }
}

struct Account: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    /// 보통 카드·통장이면 nil.
    var role: AccountRole?
    /// 충전할 때 할인되는 비율(%).
    var discount: Int?
    /// 알림에서 이 카드·통장을 가리키는 다른 말. 쉼표로 나눈다.
    var keywords: String?
    /// 이 카드·통장의 알림을 보내는 앱의 ID.
    var apps: [String]?
}

enum AllocationMode: String, Codable, CaseIterable, Identifiable {
    case none, percent, amount
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "안 정함"
        case .percent: "비율"
        case .amount: "금액"
        }
    }
}

struct SpendCategory: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var symbol = "tag"
    var mode = AllocationMode.none
    var value = 0
    /// 이 단어가 들어간 가게는 이 분류로 넣는다. 쉼표로 나눈다.
    var keywords: String?
}

/// 매달 반복되거나 한 번만 있는 예정 금액. 수입과 고정 지출에 같이 쓴다.
struct PlanItem: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var amount: Int
    var day: Int
    var repeats = true
    /// 반복이면 이 날짜가 든 달부터, 한 번이면 바로 이 날짜.
    var start: Date
    var end: Date?
    var accountID: UUID?
}

/// 거래 하나를 합계에 넣을지. auto 는 예외 규칙을 따른다.
enum Counting: String, Codable, CaseIterable, Identifiable {
    case auto, include, exclude
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: "규칙대로"
        case .include: "항상 포함"
        case .exclude: "합계에서 제외"
        }
    }
}

struct LedgerEntry: Codable, Equatable, Identifiable {
    var id = UUID()
    var date: Date
    var kind: EntryKind
    var amount: Int
    var merchant: String
    var categoryID: UUID?
    var accountID: UUID?
    /// 연결된 예정 수입이나 고정 지출.
    var planID: UUID?
    var counting = Counting.auto
    var memo = ""
    /// 알림에서 자동으로 만든 거래.
    var isAuto: Bool?
    /// 가게 결제가 아니라 계좌에서 나간 돈.
    var bankMove: Bool?
    /// 취소·환불이면 원래 결제.
    var refundOf: UUID?
    /// 상품권으로 결제하거나 충전한 금액. amount 는 실제로 낸 돈이다.
    var face: Int?
    /// 충전이면 어느 상품권인지.
    var chargeTo: UUID?
    /// 결제, 송금, 출금처럼 자세한 종류. 읽을 때는 trade 를 쓴다.
    var type: EntryType?
    /// 분류를 사람이 직접 골랐는지.
    var picked: Bool?
    /// 이 거래를 알린 앱. 은행 앱과 여러 은행을 모아 보는 앱이 함께 알릴 수 있다.
    var apps: [String]?
}

enum RuleDirection: String, Codable, CaseIterable, Identifiable {
    case both, incoming, outgoing
    var id: String { rawValue }
    var title: String {
        switch self {
        case .both: "입금·출금 모두"
        case .incoming: "입금만"
        case .outgoing: "출금만"
        }
    }
}

enum RuleAction: String, Codable, CaseIterable, Identifiable {
    case exclude, transfer, ignore
    var id: String { rawValue }
    var title: String {
        switch self {
        case .exclude: "기록하되 합계에서 제외"
        case .transfer: "내 통장끼리 이동"
        case .ignore: "자동 기록하지 않기"
        }
    }
}

struct ExclusionRule: Codable, Equatable, Identifiable {
    var id = UUID()
    var accountID: UUID?
    var direction = RuleDirection.both
    var keyword = ""
    var action = RuleAction.exclude

    /// 조건이 하나도 없으면 모든 거래가 빠지므로 쓸 수 없는 규칙으로 본다.
    var isValid: Bool { accountID != nil || !trimmedKeyword.isEmpty }
    var trimmedKeyword: String { keyword.trimmingCharacters(in: .whitespacesAndNewlines) }

    func matches(_ entry: LedgerEntry) -> Bool {
        guard isValid else { return false }
        if let accountID, accountID != entry.accountID { return false }
        switch direction {
        case .both: break
        case .incoming: if !entry.kind.isIncoming { return false }
        case .outgoing: if entry.kind.isIncoming { return false }
        }
        if trimmedKeyword.isEmpty { return true }
        return [entry.merchant, entry.memo].contains { $0.localizedCaseInsensitiveContains(trimmedKeyword) }
    }
}

struct LedgerSettings: Codable, Equatable {
    var monthStartDay = 1
    /// 남은 돈으로 계산한 금액보다 더 줄이고 싶을 때의 한도. 0은 "한도 없음"이다.
    var dailyBudget = 0
    var weeklyBudget = 0
    /// 쓰지 않고 저축할 돈.
    var savings = 0
    var lockEnabled = false
}

extension LedgerSettings {
    /// 1주일 한도가 없던 때의 백업도 읽는다.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            monthStartDay: try box.decode(Int.self, forKey: .monthStartDay),
            dailyBudget: try box.decode(Int.self, forKey: .dailyBudget),
            weeklyBudget: try box.decodeIfPresent(Int.self, forKey: .weeklyBudget) ?? 0,
            savings: try box.decode(Int.self, forKey: .savings),
            lockEnabled: try box.decode(Bool.self, forKey: .lockEnabled))
    }
}

struct LedgerData: Codable, Equatable {
    static let currentVersion = 2
    static let maxAmount = 999_999_999_999

    var version = currentVersion
    var accounts: [Account] = []
    var categories: [SpendCategory] = []
    var incomes: [PlanItem] = []
    var fixed: [PlanItem] = []
    var entries: [LedgerEntry] = []
    var rules: [ExclusionRule] = []
    var settings = LedgerSettings()
    var inbox: [InboxItem] = []
    /// 알림은 왔지만 어느 카드·통장인지 아직 고르지 않은 앱.
    var newApps: [String] = []

    static func starter() -> LedgerData {
        LedgerData(
            accounts: [
                Account(name: "은행 1"), Account(name: "은행 2"), Account(name: "지갑", role: .wallet),
                Account(name: "상품권 1", role: .prepaid, discount: 10),
                Account(name: "상품권 2", role: .prepaid, discount: 10), Account(name: "현금"),
            ],
            categories: [
                SpendCategory(name: "식비", symbol: "fork.knife"),
                SpendCategory(name: "교통", symbol: "bus"),
                SpendCategory(name: "여가", symbol: "gamecontroller"),
                SpendCategory(name: "생활", symbol: "cart"),
                SpendCategory(name: "카페·간식", symbol: "cup.and.saucer"),
                SpendCategory(name: "쇼핑", symbol: "bag"),
                SpendCategory(name: "의료", symbol: "cross.case"),
                SpendCategory(name: "교육", symbol: "book"),
                SpendCategory(name: "기타", symbol: "ellipsis.circle"),
            ])
    }

    mutating func removeAccount(_ id: UUID) {
        accounts.removeAll { $0.id == id }
        rules.removeAll { $0.accountID == id }
        for i in entries.indices {
            if entries[i].chargeTo == id {
                entries[i].chargeTo = nil
                entries[i].face = nil
            }
            if entries[i].accountID == id {
                entries[i].accountID = nil
                if !entries[i].isCharge { entries[i].face = nil }
            }
        }
        for i in incomes.indices where incomes[i].accountID == id { incomes[i].accountID = nil }
        for i in fixed.indices where fixed[i].accountID == id { fixed[i].accountID = nil }
        for i in inbox.indices where inbox[i].accountID == id { inbox[i].accountID = nil }
    }

    mutating func removeCategory(_ id: UUID) {
        categories.removeAll { $0.id == id }
        for i in entries.indices where entries[i].categoryID == id { entries[i].categoryID = nil }
    }

    mutating func removePlan(_ id: UUID) {
        incomes.removeAll { $0.id == id }
        fixed.removeAll { $0.id == id }
        for i in entries.indices where entries[i].planID == id { entries[i].planID = nil }
    }

    /// 백업 파일처럼 밖에서 온 값이 정상인지 확인한다.
    func validate() throws {
        guard version <= Self.currentVersion else { throw LedgerError.newerVersion }
        let plans = incomes + fixed
        let amounts = entries.map(\.amount) + plans.map(\.amount) + categories.map(\.value)
            + inbox.compactMap(\.amount) + entries.compactMap(\.face) + [settings.dailyBudget, settings.weeklyBudget, settings.savings]
        guard amounts.allSatisfy({ (0...Self.maxAmount).contains($0) }),
              plans.allSatisfy({ (1...31).contains($0.day) }),
              (1...31).contains(settings.monthStartDay),
              accounts.allSatisfy({ (0...50).contains($0.discount ?? 0) }),
              categories.allSatisfy({ $0.mode != .percent || $0.value <= 100 })
        else { throw LedgerError.badValue }
    }
}

extension LedgerData {
    /// 확인함이 없던 1판 파일도 읽는다.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        let saved = try box.decode(Int.self, forKey: .version)
        self.init(
            version: max(saved, Self.currentVersion),
            accounts: try box.decode([Account].self, forKey: .accounts),
            categories: try box.decode([SpendCategory].self, forKey: .categories),
            incomes: try box.decode([PlanItem].self, forKey: .incomes),
            fixed: try box.decode([PlanItem].self, forKey: .fixed),
            entries: try box.decode([LedgerEntry].self, forKey: .entries),
            rules: try box.decode([ExclusionRule].self, forKey: .rules),
            settings: try box.decode(LedgerSettings.self, forKey: .settings),
            inbox: try box.decodeIfPresent([InboxItem].self, forKey: .inbox) ?? [],
            newApps: try box.decodeIfPresent([String].self, forKey: .newApps) ?? [])
    }
}

enum LedgerError: LocalizedError {
    case newerVersion, badValue
    var errorDescription: String? {
        switch self {
        case .newerVersion: "더 새로운 버전의 앱에서 만든 파일입니다."
        case .badValue: "파일 안에 잘못된 금액이나 날짜가 있습니다."
        }
    }
}

func won(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.locale = Locale(identifier: "ko_KR")
    return (formatter.string(from: NSNumber(value: value)) ?? "\(value)") + "원"
}
