#if DEBUG
import UIKit

/// 화면 확인용 가짜 자료. 계획서의 계산 예시와 같은 금액이다.
enum DemoData {
    /// 지어낸 알림 예시. 확실한 것 2개, 확인할 것 5개, 결제가 아닌 것 1개.
    static let notices = [
        "한빛\n동네카페에서 5,500원 결제했어요",
        "예시카드\n동네카페 5,500원 승인",
        "다라뱅크\n예시카드 출금 320,000원 잔액 180,000원",
        "한빛\n서점 12,000원 결제취소",
        "한빛\n30,000원 충전 완료",
        "다라뱅크\n해외결제 USD 12.00 승인",
        "한빛\n30,000원 송금 요청이 왔어요",
        "한빛\n편의점에서 2,300원 결제했어요",
    ]

    /// 지어낸 은행과 상품권 이름을 넣은 새 가계부.
    static func named() -> LedgerData {
        var data = LedgerData.starter()
        for (index, name) in [(0, "한빛"), (1, "다라뱅크"), (3, "푸른장터"), (4, "고을장터")] {
            data.accounts[index].name = name
        }
        // 두 상품권의 충전 출금이 같은 이름으로 찍히는 경우.
        data.accounts[3].keywords = "예시공사"
        data.accounts[4].keywords = "예시공사, 고을상품권"
        return data
    }

    static func make(now: Date = Date()) -> LedgerData {
        var data = named()
        let period = BudgetEngine(data: data).period(containing: now)
        let bankA = data.accounts[0].id, bankB = data.accounts[1].id
        data.incomes = [PlanItem(name: "월급", amount: 1_500_000, day: 1, start: period.start, accountID: bankB)]
        data.fixed = [
            PlanItem(name: "월세", amount: 400_000, day: 1, start: period.start, accountID: bankB),
            PlanItem(name: "통신비", amount: 100_000, day: 31, start: period.start, accountID: bankA),
        ]
        data.settings.savings = 200_000
        data.settings.dailyBudget = 50_000
        for (index, percent) in [40, 15, 25].enumerated() {
            data.categories[index].mode = .percent
            data.categories[index].value = percent
        }
        func add(_ kind: EntryKind, _ amount: Int, _ name: String, _ category: Int?, plan: UUID? = nil,
                 counting: Counting = .auto) {
            data.entries.append(LedgerEntry(
                date: period.start.addingTimeInterval(Double(data.entries.count + 1) * 60), kind: kind, amount: amount,
                merchant: name, categoryID: category.map { data.categories[$0].id }, accountID: bankA,
                planID: plan, counting: counting))
        }
        add(.income, 1_500_000, "회사", nil, plan: data.incomes[0].id)
        add(.expense, 400_000, "집주인", nil, plan: data.fixed[0].id)
        add(.expense, 180_000, "마트", 0)
        add(.expense, 70_000, "교통카드", 1)
        add(.expense, 60_000, "영화관", 2)
        add(.refund, 10_000, "영화관", 2)
        add(.transfer, 300_000, "다라뱅크", nil)
        add(.expense, 50_000, "모임 회비", nil, counting: .exclude)
        return data
    }
}

/// 소개 영상용. 앱을 나갈 때마다 정해 둔 알림이 하나씩 온 것처럼 기록한다.
/// 단축어가 부르는 것과 같은 코드를 쓴다. 단축어가 아니면 앱 밖에서 아일랜드를 새로 띄울 수 없어 미리 띄워 둔다.
@MainActor
enum DemoFeed {
    private static var waiting = (ProcessInfo.processInfo.environment["FEED"] ?? "").components(separatedBy: "||").filter { !$0.isEmpty }

    static func prepare() {
        guard !waiting.isEmpty else { return }
        try? PaymentDisplay.prepare(LedgerStore.shared.engine.summary(at: Date()))
    }

    static func next() {
        guard !waiting.isEmpty else { return }
        let text = waiting.removeFirst()
        Task {
            let work = UIApplication.shared.beginBackgroundTask()
            defer { UIApplication.shared.endBackgroundTask(work) }
            try? await Task.sleep(for: .seconds(4))
            _ = try? await NoticeRecorder.run(text)
        }
    }
}
#endif
