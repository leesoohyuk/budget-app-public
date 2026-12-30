import XCTest
@testable import Budget

/// 데이트 통장: 넣을 때를 쓴 돈으로 세고, 그 통장으로 결제한 것은 세지 않는다. 지금 규칙만으로 어디까지 되는지 본다.
final class DateAccountTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_797_000_000)

    private func run(_ name: String, registered: Bool, rules: Bool, _ notices: [(String, String?)]) {
        var data = DemoData.named()
        let dating = Account(name: "데이트통장")
        if registered { data.accounts.append(dating) }
        if rules {
            data.rules = [ExclusionRule(accountID: dating.id, direction: .outgoing, action: .exclude),
                          ExclusionRule(accountID: dating.id, direction: .incoming, action: .ignore)]
        }
        var steps: [String] = []
        for (index, notice) in notices.enumerated() {
            let result = data.receive(notice.0, account: notice.1, at: start.addingTimeInterval(Double(index) * 60))
            steps.append("\(result.title)/\(result.note)")
        }
        let summary = BudgetEngine(data: data).summary(at: start.addingTimeInterval(600))
        print("RESULT \(name): 쓴 돈 \(summary.spent), 수입 \(summary.income), 물음 \(data.inbox.count) | \(steps.joined(separator: " | "))")
    }

    func testWhatHappensNow() {
        let send = ("한빛\n데이트통장으로 100,000원 이체", String?.none), arrive = ("데이트통장\n홍길동 100,000원 입금", String?.none)
        let pay = ("데이트통장\n동네식당에서 30,000원 결제했어요", String?.none), cancel = ("데이트통장\n동네식당 30,000원 결제취소", String?.none)
        run("1 등록만, 보냄+들어옴", registered: true, rules: false, [send, arrive])
        run("2 규칙, 보냄+들어옴", registered: true, rules: true, [send, arrive])
        run("3 규칙, 들어옴+보냄", registered: true, rules: true, [arrive, send])
        run("4 규칙, 결제", registered: true, rules: true, [pay])
        run("5 규칙, 결제+취소", registered: true, rules: true, [pay, cancel])
        run("6 규칙, 상대가 넣음", registered: true, rules: true, [("데이트통장\n김하늘 100,000원 입금", nil)])
        run("7 등록 안 함, 보냄", registered: false, rules: false, [send])
        run("8 규칙, 같은 앱이 한빛으로 이어짐, 결제", registered: true, rules: true, [("데이트통장\n동네식당에서 30,000원 결제했어요", "한빛")])
        run("9 규칙, 이름 없이 보냄+들어옴", registered: true, rules: true, [("한빛\n홍길동 100,000원 이체", nil), arrive])
    }
}
