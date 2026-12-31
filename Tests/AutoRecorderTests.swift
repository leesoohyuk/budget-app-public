#if canImport(ActivityKit)
import ActivityKit
#endif
import XCTest
@testable import Budget

/// 알림 문구는 모두 지어낸 예시다.
final class AutoRecorderTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()
    private var data = DemoData.named()
    private var bankA: UUID { data.accounts[0].id }
    private var bankB: UUID { data.accounts[1].id }
    private lazy var now = at(10, 12)

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    @discardableResult
    private func receive(_ text: String, _ account: String? = nil, after minutes: Double = 0) -> AutoResult {
        now += minutes * 60
        return data.receive(text, account: account, at: now, calendar: calendar)
    }

    private var summary: BudgetSummary { BudgetEngine(data: data, calendar: calendar).summary(at: now) }

    // MARK: 읽기

    func testReadsNotices() {
        let cases: [(String, Int?, PaymentKind, String)] = [
            ("한빛\n스타벅스에서 5,500원 결제했어요", 5_500, .expense, "스타벅스"),
            ("예시카드(1234) 승인 홍*동 12,000원 일시불 12/29 13:05 동네서점 강남점 누적 350,000원", 12_000, .expense, "동네서점 강남점"),
            ("[Web발신]\n예시카드 승인\n5,500원 일시불\n동네카페", 5_500, .expense, "동네카페"),
            ("체크카드 5,500원 결제 | 편의점 | 잔액 90,000원", 5_500, .expense, "편의점"),
            ("출금 12000원 잔액 88,000원", 12_000, .expense, ""),
            ("동네카페 5,500원 결제 (500원 적립)", 5_500, .expense, "동네카페"),
            ("예시카드 5,500원 승인취소 동네카페", 5_500, .cancel, "동네카페"),
            ("한빛 신발가게 10,000원 부분취소", 10_000, .cancel, "신발가게"),
            ("홍길동님이 30,000원을 보냈어요. 입금 완료", 30_000, .income, "홍길동"),
            ("5,500원 결제 완료 동네카페 포인트 적립 예정", 5_500, .expense, "동네카페"),
            // 방향과 상관없는 말이 섞인 알림
            ("입출금통장\n입금 3,000,000원 급여\n잔액 5,200,000원", 3_000_000, .income, "급여"),
            ("다라뱅크 입출금통장 출금 7,000원", 7_000, .expense, ""),
            ("50,000원 이체 완료\n입금계좌: 홍길동", 50_000, .expense, "홍길동"),
            ("50,000원 입금 계좌이체", 50_000, .income, "계좌이체"),
            ("예시카드 동네카페 5,500원 승인 (500원 할인받았어요)", 5_500, .expense, "동네카페"),
            ("홍길동님이 5,000원을 보냈어요", 5_000, .income, "홍길동"),
            ("홍길동님이 회원님께 5,000원을 보냈어요", 5_000, .income, "홍길동"),
            ("홍길동님에게 5,000원을 보냈어요", 5_000, .expense, "홍길동"),
            ("회원님이 홍길동님께 5,000원을 보냈어요", 5_000, .expense, "홍길동"),
            ("예시카드 20,000원 승인 전기차충전소", 20_000, .expense, "전기차충전소"),
            // 취소는 끝났고 돈만 나중에 돌아오는 알림
            ("동네카페 15,000원 결제 취소 (2~3일 후 환불예정)", 15_000, .cancel, "동네카페"),
            ("동네카페 29,000원 결제 취소 완료 (3일 내 환불 예정)", 29_000, .cancel, "동네카페"),
            ("예시카드 25,000원 일시불 온라인몰 (청구할인 적용)", 25_000, .expense, "온라인몰"),
            ("동네카페 5,500원 결제\n결제일시 12/29 13:05", 5_500, .expense, "동네카페"),
            ("예시카드 15,000원 승인 동네카페 누적금액 450,000원", 15_000, .expense, "동네카페"),
            ("이번달 첫 결제! 동네카페 5,500원 승인", 5_500, .expense, "동네카페"),
            ("동네카페 5,500원 결제 완료! 다음에 결제하면 할인 쿠폰", 5_500, .expense, "동네카페"),
            ("5,500원 결제 알려드립니다", 5_500, .expense, ""),
            ("5,000원 할인받고 45,000원 결제", 45_000, .expense, ""),
            ("동네카페 1만 5000원 결제", 15_000, .expense, "동네카페"),
            ("해외결제 USD 12.00 승인", nil, .unknown, "해외결제 USD"),
        ]
        for (text, amount, kind, merchant) in cases {
            let parsed = PaymentParser.parse(text, accountNames: ["한빛", "다라뱅크"])
            XCTAssertEqual(parsed.amount, amount, text)
            XCTAssertEqual(parsed.kind, kind, text)
            if amount != nil { XCTAssertEqual(parsed.merchant, merchant, text) }
        }
    }

    func testIgnoresNoticesWithoutMoneyMoving() {
        for text in ["30,000원 송금 요청이 왔어요", "(광고) 10,000원 받았어요", "새 기기에서 로그인했습니다",
                     "내일 카드대금 300,000원 출금 예정", "잔액 부족으로 5,500원 결제 실패", "이번 달 청구 금액 300,000원",
                     "지금 결제하면 3,000원 드려요", "30,000원 이상 결제 시 사은품 증정", "친구에게 송금하고 1,000원 받아가세요",
                     "출금 한도가 5,000,000원으로 변경되었습니다", "정기결제가 해지되었습니다 4,900원",
                     "7,900원 정기결제가 내일 진행돼요", "15,000원 환불 예정입니다"] {
            XCTAssertEqual(receive(text).status, .ignored, text)
        }
        XCTAssertTrue(data.entries.isEmpty)
        XCTAssertTrue(data.inbox.isEmpty)
    }

    // MARK: 기록

    func testRecordsPaymentWithAccountAndRememberedCategory() {
        data.entries = [LedgerEntry(date: at(1, 9), kind: .expense, amount: 1, merchant: "스타벅스",
                                    categoryID: data.categories[0].id)]
        let result = receive("한빛\n스타벅스에서 5,500원 결제했어요")
        XCTAssertEqual(result.status, .recorded)
        XCTAssertEqual(result.flow, .out)
        let entry = data.entries[1]
        XCTAssertEqual(entry.accountID, bankA)
        XCTAssertEqual(entry.categoryID, data.categories[0].id)
        XCTAssertEqual(entry.isAuto, true)
        receive("한빛트가게 4,000원 결제", after: 30)
        XCTAssertNil(data.entries[2].accountID, "‘한빛트’를 한빛로 읽지 않는다")
        receive("한빛트가게 4,100원 결제", "다라뱅크", after: 30)
        XCTAssertEqual(data.entries[3].accountID, bankB, "자동화에서 고른 통장이 먼저")
    }

    func testDuplicateWaitsForAnswer() {
        receive("한빛\n동네카페에서 5,500원 결제했어요")
        XCTAssertEqual(receive("예시카드 동네카페 5,500원 승인", after: 1).status, .needsCheck)
        XCTAssertEqual(data.inbox.map(\.reason), [.duplicate])
        XCTAssertEqual(summary.spent, 5_500)
        var same = data
        same.resolve(data.inbox[0].id, as: .same)
        XCTAssertEqual(same.entries.count, 1)
        XCTAssertTrue(same.inbox.isEmpty)
        data.resolve(data.inbox[0].id, as: .record)
        XCTAssertEqual(summary.spent, 11_000)
        // 같은 통장의 다른 가게, 또는 시간이 지난 결제는 중복이 아니다.
        XCTAssertEqual(receive("한빛\n편의점에서 5,500원 결제했어요", after: 30).status, .recorded)
        XCTAssertEqual(receive("한빛\n서점에서 5,500원 결제했어요", after: 1).status, .recorded)
    }

    func testRefundUndoesOriginalOnce() {
        receive("한빛\n동네카페에서 5,500원 결제했어요")
        let result = receive("한빛\n동네카페 5,500원 결제취소", after: 60)
        XCTAssertEqual(result.flow, .into)
        XCTAssertEqual(summary.spent, 0)
        XCTAssertEqual(data.entries[1].refundOf, data.entries[0].id)
        receive("한빛\n동네카페 5,500원 결제취소", after: 60)
        XCTAssertEqual(data.inbox.map(\.reason), [.refund], "이미 되돌린 결제를 또 되돌리지 않는다")
        receive("한빛\n동네카페 2,000원 부분취소", after: 1)
        XCTAssertEqual(data.inbox.count, 2, "일부만 취소되면 확인함으로")
        XCTAssertEqual(summary.spent, 0)
    }

    func testRefundOfExcludedPaymentStaysExcluded() {
        data.rules = [ExclusionRule(direction: .outgoing, keyword: "회식")]
        receive("한빛\n회식집에서 50,000원 결제했어요")
        XCTAssertEqual(summary.spent, 0)
        XCTAssertEqual(receive("한빛\n회식집 50,000원 결제취소", after: 60).flow, .none)
        XCTAssertEqual(summary.spent, 0, "세지 않은 결제의 취소가 쓴 돈을 줄이면 안 된다")
    }

    func testTransferPairing() {
        receive("다라뱅크\n30,000원 출금")
        XCTAssertEqual(receive("한빛\n30,000원 입금", after: 1).title, "내 통장 이동")
        XCTAssertEqual(data.entries.map(\.kind), [.transfer])
        XCTAssertEqual(summary.spent, 0)
        XCTAssertEqual(summary.income, 0)
        // 통장을 모르면 묻는다. 고르면 먼저 기록한 쪽이 이동으로 바뀐다.
        receive("70,000원 출금", after: 30)
        XCTAssertEqual(receive("한빛\n70,000원 입금", after: 1).status, .needsCheck)
        data.resolve(data.inbox[0].id, as: .transfer)
        XCTAssertEqual(data.entries.map(\.kind), [.transfer, .transfer])
        XCTAssertEqual(summary.spent, 0)
        // 가게 결제와 우연히 같은 금액의 입금은 짝짓지 않는다.
        receive("한빛\n동네카페에서 9,000원 결제했어요", after: 30)
        XCTAssertEqual(receive("다라뱅크\n홍길동 9,000원 입금", after: 1).status, .recorded)
        XCTAssertEqual(data.entries.suffix(2).map(\.kind), [.expense, .income])
    }

    func testCardBillIsNotCountedAndCanBeRemembered() {
        receive("다라뱅크\n예시카드 출금 320,000원")
        XCTAssertEqual(data.inbox.map(\.reason), [.cardBill])
        XCTAssertTrue(data.canRemember(data.inbox[0]))
        data.resolve(data.inbox[0].id, as: .cardBill, remember: true)
        XCTAssertEqual(summary.spent, 0)
        now = at(20, 12)
        XCTAssertEqual(receive("다라뱅크\n예시카드 출금 210,000원").note, "예외 규칙: 합계에서 제외")
        XCTAssertEqual(summary.spent, 0)
        receive("예시카드 동네카페 5,500원 승인", after: 1)
        XCTAssertEqual(summary.spent, 5_500, "카드값 규칙이 그 카드의 결제까지 빼면 안 된다")
    }

    func testRules() {
        data.rules = [ExclusionRule(accountID: bankA, direction: .incoming, action: .ignore),
                      ExclusionRule(keyword: "모임통장", action: .transfer)]
        XCTAssertEqual(receive("한빛\n홍길동 9,000원 입금").status, .ignored)
        receive("다라뱅크\n모임통장 50,000원 이체")
        XCTAssertEqual(data.entries.map(\.kind), [.transfer])
    }

    func testMatchesPlans() {
        data.incomes = [PlanItem(name: "월급", amount: 1_500_000, day: 10, start: at(1, 0))]
        data.fixed = [PlanItem(name: "통신비", amount: 50_000, day: 10, start: at(1, 0)),
                      PlanItem(name: "월세", amount: 400_000, day: 11, start: at(1, 0))]
        XCTAssertEqual(receive("한빛\n통신비 52,000원 자동이체 출금").status, .recorded)
        XCTAssertEqual(summary.fixedTotal, 452_000)
        XCTAssertEqual(summary.spent, 0)
        // 이름은 없고 금액과 날짜만 맞으면 묻는다.
        receive("다라뱅크\n집주인 400,000원 이체", after: 20)
        receive("다라뱅크\n회사 1,480,000원 입금", after: 20)
        XCTAssertEqual(data.inbox.map(\.reason), [.plan, .plan])
        XCTAssertEqual(summary.income, 1_500_000, "확인 전에는 월급을 두 번 세지 않는다")
        for item in data.inbox { data.resolve(item.id, as: .plan) }
        XCTAssertEqual(summary.income, 1_480_000)
        XCTAssertEqual(summary.spent, 0)
    }

    func testUnreadableNoticeIsKept() {
        XCTAssertEqual(receive("해외결제 USD 12.00 승인").status, .needsCheck)
        XCTAssertEqual(data.inbox[0].raw, "해외결제 USD 12.00 승인")
        XCTAssertEqual(data.choices(for: data.inbox[0]), [.drop])
        receive("한빛\n30,000원 충전 완료")
        XCTAssertEqual(data.inbox[1].reason, .transfer)
        XCTAssertTrue(data.entries.isEmpty)
    }

    func testDemoNotices() {
        var demo = DemoData.make(now: now)
        for text in DemoData.notices { _ = demo.receive(text, at: now) }
        XCTAssertEqual(Set(demo.inbox.map(\.reason)), [.duplicate, .cardBill, .refund, .transfer, .unreadable])
        XCTAssertEqual(demo.inbox.count, 5)
    }

    // MARK: 충전식 상품권

    private var voucherA: UUID { data.accounts[3].id }
    private var voucherB: UUID { data.accounts[4].id }

    func testChargeIsNotSpendingAndPaymentCountsRealCost() {
        // 상품권 앱 알림이 먼저, 통장 출금이 나중.
        receive("100,000원 충전 완료", "푸른장터")
        receive("다라뱅크\n출금 90,000원 예시공사 잔액 10,000원", after: 1)
        XCTAssertEqual(data.entries.count, 1)
        XCTAssertEqual(data.entries[0].accountID, bankB)
        XCTAssertEqual(summary.spent, 0)
        XCTAssertEqual(data.voucherBalance(voucherA), VoucherBalance(face: 100_000, paid: 90_000))

        let result = receive("시장반찬 10,000원 결제 완료", "푸른장터", after: 30)
        XCTAssertEqual(result.amount, 9_000)
        XCTAssertEqual(summary.spent, 9_000)
        XCTAssertEqual(data.voucherBalance(voucherA).face, 90_000)
        receive("시장반찬 10,000원 결제 취소", "푸른장터", after: 30)
        XCTAssertEqual(summary.spent, 0)
        XCTAssertEqual(data.voucherBalance(voucherA), VoucherBalance(face: 100_000, paid: 90_000))
        // 다 쓰면 실제로 낸 돈과 정확히 같다.
        for (index, amount) in [33_333, 33_333, 33_334].enumerated() {
            receive("가게\(index)번 \(amount)원 결제", "푸른장터", after: 30)
        }
        XCTAssertEqual(summary.spent, 90_000)
        XCTAssertEqual(data.voucherBalance(voucherA), VoucherBalance())
        XCTAssertTrue(data.inbox.isEmpty)
    }

    func testVoucherPaymentAtChargingStationIsSpending() {
        receive("100,000원 충전 완료", "푸른장터")
        for (index, text) in ["30,000원 결제 완료\n강남LPG충전소\n잔액 70,000원", "15,000원 결제 (충전금 사용)\n동네카페\n잔액 55,000원"].enumerated() {
            receive(text, "푸른장터", after: 30)
            XCTAssertEqual(data.voucherBalance(voucherA).face, [70_000, 55_000][index])
        }
        XCTAssertEqual(summary.spent, 27_000 + 13_500)
        receive("15,000원 결제 취소, 충전금으로 환불\n동네카페\n잔액 70,000원", "푸른장터", after: 5)
        XCTAssertEqual(summary.spent, 27_000)
        XCTAssertEqual(data.voucherBalance(voucherA).face, 70_000)
        XCTAssertTrue(data.inbox.isEmpty)
    }

    func testChargeCancelReducesBalance() {
        // 돌려받은 돈의 입금 알림이 먼저 와도, 나중에 와도 수입으로 세지 않는다.
        for depositFirst in [false, true] {
            data = DemoData.named()
            receive("다라뱅크\n출금 90,000원 푸른장터", after: 60)
            receive("100,000원 충전 완료", "푸른장터", after: 1)
            XCTAssertEqual(data.voucherBalance(voucherA).face, 100_000)
            now += 30 * 60
            if depositFirst { receive("다라뱅크\n90,000원 입금") }
            receive("100,000원 충전 취소 완료\n잔액 0원", "푸른장터", after: 1)
            if !depositFirst { receive("다라뱅크\n90,000원 입금", after: 1) }
            XCTAssertEqual(data.voucherBalance(voucherA), VoucherBalance())
            XCTAssertEqual(summary.income, 0)
            XCTAssertEqual(summary.spent, 0)
            XCTAssertTrue(data.inbox.isEmpty)
            // 그 뒤에 들어온 같은 금액은 진짜 수입이다.
            receive("다라뱅크\n90,000원 입금", after: 60)
            XCTAssertEqual(summary.income, 90_000)
        }
    }

    func testUnknownChargeCancelIsAskedAndReducesBalance() {
        data.fixVoucher(voucherA, to: 50_000, as: .charged, at: now)
        receive("30,000원 충전 취소, 27,000원 환불\n잔액 20,000원", "푸른장터", after: 30)
        XCTAssertEqual(data.inbox.map(\.reason), [.refund])
        XCTAssertTrue(data.isChargeCancel(data.inbox[0]))
        data.resolve(data.inbox[0].id, as: .record)
        XCTAssertEqual(data.voucherBalance(voucherA), VoucherBalance(face: 20_000, paid: 18_000))
        XCTAssertEqual(summary.spent, 0)
    }

    func testBankNoticeFirstThenVoucherNotice() {
        // 통장 이름만으로 충전을 알면 할인율로 계산하고, 뒤에 온 알림으로 맞춘다.
        receive("다라뱅크\n푸른장터상품권 85,000원 출금")
        XCTAssertEqual(data.voucherBalance(voucherA).face, 94_444)
        receive("100,000원 충전 완료", "푸른장터", after: 1)
        XCTAssertEqual(data.voucherBalance(voucherA), VoucherBalance(face: 100_000, paid: 85_000))
        // 이름 없는 출금도 뒤에 충전 알림이 오면 지출에서 빠진다.
        receive("다라뱅크\n45,000원 출금", after: 30)
        XCTAssertEqual(summary.spent, 45_000)
        receive("50,000원 충전", "고을장터", after: 1)
        XCTAssertEqual(summary.spent, 0)
        XCTAssertEqual(data.voucherBalance(voucherB), VoucherBalance(face: 50_000, paid: 45_000))
        XCTAssertEqual(data.entries.count, 2)
    }

    func testAsksWhichVoucher() {
        receive("다라뱅크\n출금 90,000원 예시공사")
        XCTAssertEqual(data.inbox.map(\.reason), [.charge])
        XCTAssertEqual(data.choices(for: data.inbox[0]), [.charge(voucherA), .charge(voucherB), .record, .drop])
        data.resolve(data.inbox[0].id, as: .charge(voucherB))
        XCTAssertEqual(data.voucherBalance(voucherB), VoucherBalance(face: 100_000, paid: 90_000))
        XCTAssertEqual(summary.spent, 0)
    }

    func testPendingPaymentIsNotReportedAsMissingBalance() {
        data.fixVoucher(voucherB, to: 50_000, as: .charged, at: now)
        receive("떡집 5,000원 결제 잔액 45,000원", "고을장터")
        receive("떡집 5,000원 결제 잔액 40,000원", "고을장터", after: 1)
        XCTAssertEqual(data.inbox.map(\.reason), [.duplicate])
        data.resolve(data.inbox[0].id, as: .record)
        XCTAssertEqual(data.voucherBalance(voucherB).face, 40_000)
        XCTAssertEqual(summary.spent, 9_000)
    }

    func testWithdrawalWithoutBankNameIsCharge() {
        receive("푸른장터상품권 90,000원 출금")
        XCTAssertEqual(data.voucherBalance(voucherA), VoucherBalance(face: 100_000, paid: 90_000))
        XCTAssertNil(data.entries[0].accountID)
    }

    func testChargeNoticeWithBothAmounts() {
        receive("100,000원 충전 완료 결제금액 93,000원", "고을장터")
        XCTAssertEqual(data.voucherBalance(voucherB), VoucherBalance(face: 100_000, paid: 93_000))
    }

    func testBalanceInNoticeFindsMissedPayments() {
        receive("시장반찬 10,000원 결제 잔액 40,000원", "고을장터")
        XCTAssertEqual(data.voucherBalance(voucherB).face, 40_000, "처음이면 원래 있던 잔액으로 본다")
        XCTAssertEqual(summary.spent, 9_000)
        receive("떡집 5,000원 결제 잔액 32,000원", "고을장터", after: 30)
        XCTAssertEqual(data.inbox.map(\.reason), [.balance])
        XCTAssertEqual(data.inbox[0].amount, 3_000)
        data.resolve(data.inbox[0].id, as: .record)
        XCTAssertEqual(data.voucherBalance(voucherB).face, 32_000)
        XCTAssertEqual(summary.spent, 9_000 + 4_500 + 2_700)
    }

    func testFixBalanceByHand() {
        data.fixVoucher(voucherA, to: 50_000, as: .charged, at: now)
        XCTAssertEqual(summary.spent, 0)
        data.fixVoucher(voucherA, to: 30_000, as: .spent, at: now)
        XCTAssertEqual(summary.spent, 18_000)
        data.fixVoucher(voucherA, to: 33_000, as: .bonus, at: now)
        XCTAssertEqual(data.voucherBalance(voucherA), VoucherBalance(face: 33_000, paid: 27_000))
        data.removeAccount(voucherA)
        XCTAssertTrue(data.entries.allSatisfy { $0.face == nil })
    }

    func testVoucherAndRegisteredCardAreOnePayment() {
        receive("한빛\n시장반찬 10,000원 결제")
        receive("시장반찬 10,000원 결제", "푸른장터", after: 1)
        XCTAssertEqual(data.entries.count, 1)
        XCTAssertEqual(data.entries[0].accountID, voucherA)
        XCTAssertEqual(summary.spent, 9_000)
        receive("한빛\n시장반찬 10,000원 결제", after: 1)
        XCTAssertEqual(data.entries.count, 1)
        XCTAssertEqual(summary.spent, 9_000)
        XCTAssertTrue(data.inbox.isEmpty)
    }

    func testWalletAndCardAreOnePayment() {
        XCTAssertEqual(receive("스타벅스\n₩5,500", "지갑").status, .recorded)
        XCTAssertEqual(data.entries[0].merchant, "스타벅스")
        XCTAssertEqual(PaymentParser.parse("예시카드 M\nGS25 역삼점\n₩5,500", fromWallet: true).merchant, "GS25 역삼점")
        receive("한빛\n스타벅스 강남점에서 5,500원 결제했어요", after: 1)
        XCTAssertEqual(data.entries.map(\.accountID), [bankA])
        XCTAssertEqual(summary.spent, 5_500)
        // 다른 가게면 합치지 않고 묻는다.
        receive("편의점\n₩5,500", "지갑", after: 1)
        XCTAssertEqual(data.inbox.map(\.reason), [.duplicate])
    }

    func testKeywordsFindVoucher() {
        receive("다라뱅크\n고을상품권 45,000원 출금")
        XCTAssertEqual(data.voucherBalance(voucherB), VoucherBalance(face: 50_000, paid: 45_000))
    }

    // MARK: 보안

    func testVerificationCodesAreNeverStored() {
        for text in ["이체 인증번호 123456", "[한빛] 결제 승인 본인확인 482910", "출금 OTP 998877 입력", "5,500원 결제 인증번호는 123456"] {
            XCTAssertEqual(receive(text).status, .ignored, text)
        }
        XCTAssertTrue(data.inbox.isEmpty)
        // 다른 말로 온 번호도 확인함에는 가려서 남긴다.
        receive("이체 확인용 번호 123456")
        XCTAssertEqual(data.inbox.map(\.raw), ["이체 확인용 번호 ••••"])
        XCTAssertEqual(PaymentParser.maskedCodes("해외결제 USD 12.00 / 1만 5000원"), "해외결제 USD 12.00 / 1만 5000원")
    }

    func testHugeBalanceDoesNotBreakLedger() throws {
        for balance in ["9223372036854775807", "99999999999999", "999999999999"] {
            receive("떡집 5,000원 결제 잔액 \(balance)원", "고을장터", after: 30)
            XCTAssertNoThrow(try LedgerFile.decode(LedgerFile.encode(data)), balance)
        }
    }

    /// 단축어를 직접 실행하면 내용이 비어 온다. 가계부는 그대로여야 한다.
    func testEmptyNotice() {
        var data = LedgerData()
        let before = data
        XCTAssertEqual(data.receive("\n\n ", app: "").status, .ignored)
        XCTAssertEqual(data, before)
    }

    #if canImport(UIKit)
    /// 기록을 늦게 읽어 잠금 설정이 나중에 켜져도, 본인 확인 없이는 열리지 않는다.
    @MainActor
    func testLockOpensOnlyAfterCheckInSameVisit() {
        let lock = LockSession()
        XCTAssertFalse(lock.unlocked)
        let first = lock.visit
        lock.open(first)
        XCTAssertTrue(lock.unlocked)
        lock.close()
        lock.open(first)
        XCTAssertFalse(lock.unlocked, "앱을 나가기 전에 시작한 확인으로 열리면 안 된다")
        lock.open(lock.visit)
        XCTAssertTrue(lock.unlocked)
    }
    #endif

    // MARK: 파일

    func testReadsOldFileWithoutInbox() throws {
        receive("해외결제 USD 12.00 승인")
        XCTAssertEqual(try LedgerFile.decode(LedgerFile.encode(data)).inbox.count, 1)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: LedgerFile.encode(data)) as? [String: Any])
        json["inbox"] = nil
        json["version"] = 1
        let old = try LedgerFile.decode(JSONSerialization.data(withJSONObject: json))
        XCTAssertTrue(old.inbox.isEmpty)
        XCTAssertEqual(old.version, LedgerData.currentVersion)
    }

    func testLongNumbersAreMaskedButEndingsStay() {
        let account = ["110", "222", "333444"].joined(separator: "-"), card = Array(repeating: "1234", count: 4).joined(separator: " ")
        for number in [account, card, "11022233344", "123456"] {
            XCTAssertEqual(PaymentParser.maskedAccounts("다라 (\(number)) 출금 5,500원"), "다라 (••••) 출금 5,500원", number)
        }
        for text in ["여행 통장 (1234)\n출금 14,000원 | 매점", "승인 15000원 2026-11-10 12:30", "₩15000 매점", "잔액 1,234,567원"] {
            XCTAssertEqual(PaymentParser.maskedAccounts(text), text)
        }
    }

    /// 단축어 하나로 여러 앱의 알림을 받아도, 앱을 이어 두면 이름이 없는 알림도 맞는 통장으로 간다.
    func testNoticeAppLinksToAccount() throws {
        var data = LedgerData.starter()
        let first = data.accounts[0].id, second = data.accounts[1].id, voucher = data.accounts[3].id
        _ = data.receive("동네책방에서 1,000원 결제했어요", app: "com.example.a")
        XCTAssertNil(data.entries.last?.accountID)
        XCTAssertEqual(data.newApps, ["com.example.a"])
        _ = data.receive("(광고) 할인 쿠폰 도착", app: "com.example.ad")
        XCTAssertEqual(data.newApps, ["com.example.a"], "결제 알림이 아닌 앱은 묻지 않는다")

        data.link(app: "com.example.a", to: first)
        XCTAssertTrue(data.newApps.isEmpty)
        _ = data.receive("동네빵집에서 2,000원 결제했어요", account: data.accounts[1].name, app: "com.example.a")
        XCTAssertEqual(data.entries.last?.accountID, first, "이어 둔 앱이 먼저다")

        data.link(app: "com.example.a", to: second)
        XCTAssertNil(data.accounts[0].apps, "앱 하나는 카드·통장 하나에만 잇는다")
        _ = data.receive("동네꽃집에서 3,000원 결제했어요", app: "com.example.a")
        XCTAssertEqual(data.entries.last?.accountID, second)

        data.link(app: "com.example.v", to: voucher)
        _ = data.receive("100,000원 충전 완료", app: "com.example.v")
        XCTAssertEqual(data.voucherBalance(voucher).face, 100_000, "글에 상품권 이름이 없어도 충전으로 안다")

        let copy = try LedgerFile.decode(try LedgerFile.encode(data))
        XCTAssertEqual(copy.accounts, data.accounts, "백업에도 남는다")
        XCTAssertEqual(copy.newApps, data.newApps)
        data.removeAccount(second)
        _ = data.receive("동네시장에서 4,000원 결제했어요", app: "com.example.a")
        XCTAssertEqual(data.newApps, ["com.example.a"], "통장을 지우면 다시 묻는다")
        _ = data.receive("동네식당에서 5,000원 결제했어요", app: "")
        XCTAssertEqual(data.newApps, ["com.example.a"], "앱을 모르는 알림도 기록한다")
        XCTAssertEqual(data.entries.last?.amount, 5_000)
    }

    #if canImport(UIKit)
    /// 앱에 든 단축어가 서명된 파일인지, 다른 앱 ID에는 건네주지 않는지 본다.
    func testShortcutFile() throws {
        let file = try ShortcutFile.url()
        XCTAssertEqual(file.lastPathComponent, "결제 알림 기록.shortcut")
        XCTAssertTrue(try Data(contentsOf: file).starts(with: Data("AEA1".utf8)))
        XCTAssertThrowsError(try ShortcutFile.url(app: "com.example.other"))
    }

    @MainActor
    func testPopoverSide() {
        let screen = CGRect(x: 0, y: 60, width: 440, height: 860)
        func above(_ y: CGFloat) -> Bool {
            AskPopover.opensAbove(button: CGRect(x: 20, y: y, width: 90, height: 40), screen: screen, need: 190)
        }
        XCTAssertTrue(above(700)); XCTAssertTrue(above(250)); XCTAssertFalse(above(200)); XCTAssertFalse(above(100))
    }

    /// 가계부를 저장하지 못하면 단축어에 알리고, 받은 알림은 점검 기록에 남긴다.
    @MainActor
    func testUnsavedNoticeIsLogged() async {
        let store = LedgerStore(url: URL.temporaryDirectory.appendingPathComponent("no-such-folder/ledger.json"))
        do {
            try await NoticeRecorder.run("한빛\n동네문구에서 4,300원 결제했어요", store: store)
            XCTFail("저장하지 못했다고 알려야 한다")
        } catch {}
        XCTAssertTrue(store.data.entries.isEmpty)
        XCTAssertEqual(ProbeStore.load().first?.amount, 4_300)
        XCTAssertTrue(ProbeStore.load().first?.note?.contains("기록하지 못함") == true)
    }

    /// 앞 결제의 표시 시간이 끝나도 뒤 결제의 아일랜드는 남는다.
    @MainActor
    func testEarlierPaymentKeepsLaterIsland() async throws {
        var data = LedgerData.starter()
        let before = BudgetEngine(data: data).summary(at: Date())
        let result = data.receive("동네카페에서 5,500원 결제했어요")
        let steps = PaymentAttributes.steps(result, before: before, after: BudgetEngine(data: data).summary(at: Date()))
        func alive() -> Bool { Activity<PaymentAttributes>.activities.contains { $0.activityState == .active } }
        await PaymentDisplay.endAll()
        let first = Task { try await PaymentDisplay.show(steps) }
        try await Task.sleep(for: .milliseconds(100))
        let second: Int?
        do { second = try await PaymentDisplay.show(steps).turn } catch { throw XCTSkip("아일랜드를 띄울 수 없음: \(error)") }
        let earlier = try await first.value.turn
        await PaymentDisplay.hide(after: 0, turn: try XCTUnwrap(earlier))
        XCTAssertTrue(alive(), "앞 결제가 뒤 결제의 표시를 지우면 안 된다")
        await PaymentDisplay.hide(after: 0, turn: try XCTUnwrap(second))
        try await Task.sleep(for: .seconds(1))
        XCTAssertFalse(alive())
    }

    /// 단축어가 부르는 길을 그대로 지나가도 가계부에 한 번만 남는지 본다.
    @MainActor
    func testRecorderWritesSharedLedger() async throws {
        let store = LedgerStore.shared, saved = store.data
        defer { store.update { $0 = saved } }
        store.update { $0 = .starter() }
        try await NoticeRecorder.run("한빛\n동네카페에서 5,500원 결제했어요", pretend: true)
        XCTAssertTrue(store.data.entries.isEmpty)
        let message = try await NoticeRecorder.run("한빛\n동네카페에서 5,500원 결제했어요")
        XCTAssertEqual(message, "기록함 · 결제 · 카페·간식", "단축어에 남은 돈을 돌려주지 않는다")
        XCTAssertEqual(LedgerStore().data.entries.map(\.amount), [5_500], "파일에도 저장됨")
        XCTAssertEqual(ProbeStore.load().first?.note, message)
        await PaymentDisplay.endAll()
    }
    #endif
}
