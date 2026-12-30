import XCTest
@testable import Budget

/// 검토에서 나온 의심스러운 상황을 그대로 돌려 본다. 이름과 금액은 모두 지어냈다.
final class ReviewTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()
    private var data = DemoData.named()
    private lazy var now = at(12, 10)

    private func at(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
    }

    @discardableResult
    private func receive(_ text: String, _ account: String? = nil, after minutes: Double = 0) -> AutoResult {
        now += minutes * 60
        return data.receive(text, account: account, at: now, calendar: calendar)
    }

    private var summary: BudgetSummary { BudgetEngine(data: data, calendar: calendar).summary(at: now) }

    /// 알림 하나를 새 가계부에 넣었을 때 바로 기록된 종류. 묻거나 넘기면 그 이름을 돌려준다.
    private func outcome(_ text: String) -> String {
        data = DemoData.named()
        let result = receive(text)
        switch result.status {
        case .needsCheck: return "물음(\(data.inbox.last?.amount.map(String.init) ?? "금액 모름"))"
        case .ignored: return "넘김"
        case .recorded: return "\(data.entries.last!.kind.rawValue)(\(data.entries.last!.amount))"
        }
    }

    private func check(_ name: String, _ text: String, _ allowed: [String], line: UInt = #line) {
        let got = outcome(text)
        XCTAssertTrue(allowed.contains(got), "재현 \(name): \(got)", line: line)
    }

    private let expense = EntryKind.expense.rawValue, income = EntryKind.income.rawValue

    func testArrowWithOtherBank() {
        check("1a 남의 은행에서 받은 돈", "한빛\n우리은행 → 홍길동 50,000원 입금", ["\(income)(50000)", "물음(50000)"])
        check("1b 남의 은행으로 보낸 돈", "한빛\n홍길동 → 우리은행 50,000원 출금", ["\(expense)(50000)", "물음(50000)"])
    }

    func testCancelWords() {
        check("4a 취소 불가 안내", "한빛\n동네식당 18,000원 결제 완료 (조리 시작 후 취소 불가)", ["\(expense)(18000)"])
        check("4b 환불 불가 안내", "한빛\n기차표 50,000원 결제 완료. 출발 후 환불 불가.", ["\(expense)(50000)"])
        data = DemoData.named()
        receive("한빛\n동네식당에서 18,000원 결제했어요")
        receive("한빛\n동네식당 18,000원 결제 완료 (조리 시작 후 취소 불가)", after: 1_440)
        XCTAssertEqual(summary.spent, 36_000, "재현 4c 단골 가게면 앞 결제를 취소로 되돌림")
    }

    func testBenefitWords() {
        check("5a 출금과 캐시백", "한빛\n10,000원 출금 · 캐시백 받았어요", ["\(expense)(10000)", "물음(10000)"])
        check("5b 사용과 포인트", "한빛\n동네카페 5,000원 사용 (포인트 받음)", ["\(expense)(5000)", "물음(5000)"])
    }

    func testNoticesBeforeMoneyMoves() {
        check("6a 출금 예정", "한빛\n출금 예정 안내\n12월 25일 50,000원 자동이체 (현재 잔액 200,000원)", ["넘김", "물음(50000)"])
        check("6b 정기결제 등록", "한빛\n정기결제 등록이 완료되었습니다.\n영화구독 17,000원 결제 (매월 15일 승인)", ["넘김", "물음(17000)"])
    }

    func testRealPaymentWithHelpText() {
        check("6c 문의 전화가 붙은 출금", "한빛 12/01 출금 15,000원 동네카페 문의:1588-0000", ["\(expense)(15000)", "물음(15000)"])
        check("6d 적립 광고가 붙은 결제", "한빛 12/01 일시불 30,000원 온라인몰 (최대 5% 적립)", ["\(expense)(30000)", "물음(30000)"])
    }

    func testAmountsLeftOut() {
        check("10a 주문 금액", "한빛\n동네식당 주문 18,000원 결제 완료", ["\(expense)(18000)", "물음(18000)"])
        check("10b 이번 달 관리비", "한빛\n이번 달 관리비 150,000원 자동이체 출금", ["\(expense)(150000)", "물음(150000)"])
        check("10c 소수점 원화", "한빛\n동네카페 15,000.00 KRW 승인", ["\(expense)(15000)", "물음(15000)"])
    }

    func testSameCancelTwice() {
        receive("한빛\n온라인몰에서 30,000원 결제했어요")
        receive("한빛\n온라인몰 10,000원 부분취소", after: 60)
        receive("한빛\n온라인몰 10,000원 부분취소", after: 1)
        XCTAssertEqual(summary.spent, 20_000, "재현 2a 같은 부분 취소 알림 두 번")

        data = DemoData.named()
        receive("한빛\n동네카페에서 10,000원 결제했어요")
        receive("한빛\n동네카페에서 10,000원 결제했어요", after: 1_440)
        receive("한빛\n동네카페 10,000원 결제취소", after: 60)
        receive("한빛\n동네카페 10,000원 결제취소", after: 1)
        XCTAssertEqual(summary.spent, 10_000, "재현 2b 취소 알림 두 번에 어제 결제까지 취소")
    }

    func testCancelPicksSameAccount() {
        receive("시장반찬 10,000원 결제 완료", "푸른장터")
        receive("다라뱅크\n시장반찬에서 10,000원 결제했어요", after: 1_440)
        let first = data.entries[0].id
        receive("시장반찬 10,000원 결제 취소", "푸른장터", after: 60)
        XCTAssertEqual(data.entries.last?.refundOf, first, "재현 2c 다른 카드의 결제를 취소로 짝지음")
    }

    func testVoucherCharge() {
        let voucher = data.accounts[3].id
        receive("다라뱅크\n90,000원 입금 푸른장터 충전 환급")
        XCTAssertFalse(data.entries.contains { $0.isCharge }, "재현 3 충전 환급 입금을 새 충전으로")

        data = DemoData.named()
        receive("교통카드 충전 10,000원 결제 완료", "푸른장터")
        XCTAssertFalse(data.entries.contains { $0.isCharge }, "재현 7a 상품권으로 산 충전을 상품권 충전으로")

        data = DemoData.named()
        receive("10,000원 충전 완료 (보유금액 150,000원)", "푸른장터")
        XCTAssertEqual(data.entries.last?.face, 10_000, "재현 7b 보유금액을 충전액으로")

        data = DemoData.named()
        receive("100,000원 충전 완료", "푸른장터")
        receive("100,000원 충전 완료", "푸른장터", after: 1)
        XCTAssertTrue(data.voucherBalance(data.accounts[3].id).face == 100_000 || !data.inbox.isEmpty, "재현 7c 같은 충전 알림 두 번")
        _ = voucher
    }

    /// 고치면서 새로 생길 수 있는 문제.
    func testStillRightAfterFixes() {
        // 정말 두 번 충전했으면 확인함에서 충전으로 남긴다.
        let voucher = data.accounts[3].id
        receive("100,000원 충전 완료", "푸른장터")
        receive("100,000원 충전 완료", "푸른장터", after: 1)
        data.resolve(data.inbox[0].id, as: .record)
        XCTAssertEqual(data.voucherBalance(voucher).face, 200_000)
        XCTAssertEqual(summary.spent, 0, "충전은 쓴 돈이 아니다")
        // 두 앱이 알린 취소는 묻지 않고 하나로 본다.
        receive("시장반찬 10,000원 결제 완료", "푸른장터", after: 30)
        receive("시장반찬 10,000원 결제 취소", "푸른장터", after: 30)
        receive("한빛\n시장반찬 10,000원 결제취소", after: 1)
        XCTAssertEqual(data.voucherBalance(voucher).face, 200_000)
        XCTAssertTrue(data.inbox.isEmpty)

        check("진짜 취소", "한빛\n동네식당 18,000원 결제 취소 안내", ["물음(18000)"])
        check("이번 달 쓴 돈 안내", "한빛\n이번 달 카드 사용금액 350,000원", ["물음(금액 모름)", "넘김"])
        check("권하는 광고", "한빛\n결제하면 3,000원 드려요 (최대 5회)", ["넘김"])
        check("내 통장에서 보낸 돈", "한빛\n내 통장 → 우리은행 50,000원 이체", ["\(expense)(50000)", "물음(50000)"])
        check("주문과 결제 금액", "한빛\n동네식당 주문금액 20,000원 결제금액 18,000원 결제 완료", ["\(expense)(18000)"])
        check("예정 뒤 완료", "한빛\n출금 예정이던 통신비\n50,000원 출금 완료", ["\(expense)(50000)", "물음(50000)"])
    }

    func testVoucherCancelFromCard() {
        receive("다라뱅크\n출금 90,000원 푸른장터")
        receive("100,000원 충전 완료", "푸른장터", after: 1)
        receive("시장반찬 10,000원 결제 완료", "푸른장터", after: 30)
        receive("한빛\n시장반찬에서 10,000원 결제했어요", after: 1)
        receive("한빛\n시장반찬 10,000원 결제취소", after: 60)
        XCTAssertEqual(data.voucherBalance(data.accounts[3].id).face, 100_000, "재현 9 카드 알림으로 취소하면 상품권 잔액이 안 돌아옴")
    }

    func testRefundOfFixedCost() {
        data.incomes = [PlanItem(name: "월급", amount: 2_000_000, day: 1, start: at(11, 1))]
        data.fixed = [PlanItem(name: "통신비", amount: 50_000, day: 25, start: at(11, 1))]
        now = at(11, 25)
        receive("한빛\n통신비 50,000원 자동이체 출금")
        now = at(12, 2)
        receive("한빛\n통신비 50,000원 결제취소")
        XCTAssertEqual(summary.remaining, 2_000_000, "재현 8a 지난달 고정 지출의 환불")
        now = at(12, 25)
        receive("한빛\n통신비 50,000원 자동이체 출금")
        XCTAssertEqual(data.entries.last?.planID, data.fixed[0].id, "재현 8b 환불 뒤 이번 달 고정 지출이 일반 지출로")
        XCTAssertEqual(summary.remaining, 2_000_000, "재현 8b 이번 달 고정 지출을 낸 뒤에도 환불액이 남는다")

        data.entries = []; data.inbox = []
        now = at(12, 25)
        receive("한빛\n통신비 50,000원 자동이체 출금")
        receive("한빛\n통신비 50,000원 결제취소", after: 1_440)
        receive("한빛\n통신비 50,000원 자동이체 출금", after: 1_440)
        XCTAssertEqual(summary.remaining, 1_950_000, "재현 8c 취소하고 다시 낸 고정 지출")
    }
}
