import XCTest
@testable import Budget

/// 알림의 종류와 분류를 구별하는지 본다. 문구는 모두 지어낸 예시다.
final class NoticeTypeTests: XCTestCase {
    private var data = DemoData.named()
    private var now = Date(timeIntervalSince1970: 1_796_000_000)

    @discardableResult
    private func receive(_ text: String, after minutes: Double = 30) -> AutoResult {
        now += minutes * 60
        return data.receive(text, at: now)
    }

    private func category(_ name: String) -> UUID { data.categories.first { $0.name.contains(name) }!.id }

    func testTellsTypesApart() {
        let cases: [(String, Int, EntryType, String)] = [
            // 결제
            ("한빛\n동네카페에서 5,500원 결제했어요", 5_500, .payment, "동네카페"),
            ("[Web발신]\n예시카드(1234)승인\n홍*동\n12,000원 일시불\n12/29 13:05\n동네서점\n누적 350,000원", 12_000, .payment, "동네서점"),
            ("동네서점\n-12,000원", 12_000, .payment, "동네서점"),
            ("한빛페이 결제 완료\n가맹점: 동네서점\n결제금액: 13,000원\n주문금액 15,000원", 13_000, .payment, "동네서점"),
            ("동네서점 정가 20,000원 할인 5,000원 결제금액 15,000원", 15_000, .payment, "동네서점"),
            ("체크카드 사용 7,000원 분식집 잔액 50,000원", 7_000, .payment, "분식집"),
            ("3만 2천원 결제 완료 신발가게", 32_000, .payment, "신발가게"),
            ("예시카드 6개월 할부 120,000원 가구점", 120_000, .payment, "가구점"),
            ("동네서점 9,900원 결제 완료. 취소는 앱에서 할 수 있어요.", 9_900, .payment, "동네서점"),
            ("예시카드 8,000원 승인 동네서점\n결제 예정 금액 350,000원", 8_000, .payment, "동네서점"),
            // 나간 돈
            ("다라뱅크\n출금 50,000원\n잔액 90,000원\n홍길동", 50_000, .withdrawal, "홍길동"),
            ("다라뱅크\nATM 출금 100,000원", 100_000, .cash, ""),
            ("현금 100,000원 인출 잔액 20,000원", 100_000, .cash, ""),
            ("홍길동님에게 30,000원을 보냈어요", 30_000, .sent, "홍길동"),
            ("30,000원 송금 완료\n받는 분: 홍길동", 30_000, .sent, "홍길동"),
            ("내 한빛통장 → 홍길동\n30,000원 이체", 30_000, .sent, "홍길동"),
            ("다라뱅크\n자동이체 출금 45,000원 도시가스", 45_000, .autopay, "도시가스"),
            // 들어온 돈
            ("입금 30,000원\n홍길동\n잔액 120,000원", 30_000, .deposit, "홍길동"),
            ("홍길동님이 30,000원을 보냈어요", 30_000, .received, "홍길동"),
            ("홍길동 → 내 한빛통장\n30,000원 입금", 30_000, .deposit, "홍길동"),
            ("다라뱅크\n이자 1,234원 입금", 1_234, .interest, "이자"),
            ("캐시백 1,200원 입금됐어요", 1_200, .cashback, ""),
            ("홍길동\n+30,000원", 30_000, .deposit, "홍길동"),
            // 돌아온 돈
            ("예시카드 5,500원 승인취소 동네카페", 5_500, .cancel, "동네카페"),
            ("동네서점 12,000원 환불 완료", 12_000, .refund, "동네서점"),
            ("홍길동 30,000원 송금 취소 완료", 30_000, .moveCancel, "홍길동"),
        ]
        for (text, amount, type, merchant) in cases {
            let parsed = PaymentParser.parse(text, accountNames: ["한빛", "다라뱅크"])
            XCTAssertEqual(parsed.type, type, text)
            XCTAssertEqual(parsed.amount, amount, text)
            XCTAssertEqual(parsed.merchant, merchant, text)
        }
    }

    /// 줄 나누기, 말끝, 순서가 다른 알림. 앞의 표와 겹치지 않는 모양만 모았다.
    func testMoreWordings() {
        let cases: [(String, Int, EntryType, String)] = [
            ("5,500원 결제\n동네서점", 5_500, .payment, "동네서점"),
            ("결제 완료 5,500원\n동네서점 | 한빛카드", 5_500, .payment, "동네서점"),
            ("동네서점에서 총 5,500원을 결제했습니다.", 5_500, .payment, "동네서점"),
            ("₩5,500 결제됨 · 동네서점", 5_500, .payment, "동네서점"),
            ("한빛카드 정기결제 9,900원 승인 별빛음악", 9_900, .payment, "별빛음악"),
            ("5,500원을 썼어요\n동네서점", 5_500, .payment, "동네서점"),
            ("출금 5,500원\n동네서점\n잔액 90,000원", 5_500, .withdrawal, "동네서점"),
            ("5,500원이 출금되었습니다. (홍길동)", 5_500, .withdrawal, "홍길동"),
            ("홍길동님께 5,500원 송금했습니다", 5_500, .sent, "홍길동"),
            ("5,500원 이체했어요 홍길동", 5_500, .sent, "홍길동"),
            ("통신요금 55,000원 자동납부 완료", 55_000, .autopay, "통신요금"),
            ("홍길동에게 5,500원을 받았어요", 5_500, .received, "홍길동"),
            ("5,500원이 입금되었습니다\n홍길동", 5_500, .deposit, "홍길동"),
            ("급여 2,500,000원이 들어왔어요", 2_500_000, .deposit, "급여"),
            ("입금 250만원 회사", 2_500_000, .deposit, "회사"),
            ("동네서점 결제가 취소됐어요 5,500원", 5_500, .cancel, "동네서점"),
            ("[취소] 동네서점 5,500원", 5_500, .cancel, "동네서점"),
            ("동네서점에서 5,500원이 환불되었어요", 5_500, .refund, "동네서점"),
        ]
        for (text, amount, type, merchant) in cases {
            let parsed = PaymentParser.parse(text, accountNames: ["한빛", "다라뱅크"])
            XCTAssertEqual(parsed.type, type, text)
            XCTAssertEqual(parsed.amount, amount, text)
            XCTAssertEqual(parsed.merchant, merchant, text)
        }
    }

    func testCardBillIsItsOwnType() {
        for text in ["다라뱅크\n예시카드 출금 320,000원", "다라뱅크\n카드대금 320,000원 출금"] {
            let parsed = PaymentParser.parse(text, accountNames: ["다라뱅크"])
            XCTAssertEqual(parsed.type, .cardBill, text)
            XCTAssertTrue(parsed.isCardBill, text)
        }
        XCTAssertFalse(PaymentParser.parse("예시카드 출금 5,500원 동네카페").isCardBill, "체크카드로 가게에서 쓴 돈")
    }

    func testNotPayments() {
        for text in ["결제가 완료되지 않았습니다 5,500원", "한도 초과로 5,500원 승인이 안 됐어요", "홍길동님에게 5,000원을 입금해 주세요",
                     "최대 5,000원 할인 쿠폰이 도착했어요", "친구 초대하면 3,000원", "관심 상품이 9,900원으로 하락", "출금 가능 금액 50,000원",
                     "5,000원 받기 이벤트", "입금 확인 중입니다 30,000원"] {
            XCTAssertEqual(receive(text).status, .ignored, text)
        }
        XCTAssertTrue(data.entries.isEmpty && data.inbox.isEmpty)
    }

    func testDoubtfulNoticesAreAskedNotGuessed() {
        for text in ["5,000원 결제 3,000원 승인", "다라뱅크\n동네서점 300,000원 출금\n내일 처리 예정", "입금 취소 5,000원"] {
            XCTAssertEqual(receive(text).status, .needsCheck, text)
        }
        XCTAssertTrue(data.entries.isEmpty)
    }

    func testPartialRefundFindsOriginal() {
        receive("한빛 신발가게에서 30,000원 결제했어요")
        XCTAssertEqual(receive("한빛 신발가게 10,000원 부분취소").status, .recorded)
        XCTAssertEqual(data.entries[1].refundOf, data.entries[0].id)
        XCTAssertEqual(data.entries[1].categoryID, category("쇼핑"))
        receive("한빛 신발가게 20,000원 부분취소")
        XCTAssertEqual(BudgetEngine(data: data).summary(at: now).spent, 0)
        XCTAssertEqual(receive("한빛 신발가게 1,000원 부분취소").status, .needsCheck, "낸 돈보다 많이 돌려받을 수 없다")
        // 상품권은 실제로 낸 돈의 비율만큼 돌아온다.
        receive("푸른장터 반찬가게에서 20,000원 결제")
        receive("푸른장터 반찬가게 5,000원 부분취소")
        XCTAssertEqual(data.entries.suffix(2).map(\.amount), [18_000, 4_500])
    }

    // MARK: 분류

    func testClassifiesNewStores() {
        for (text, name) in [("동네카페에서 5,500원 결제", "카페"), ("편의점에서 2,300원 결제", "식비"), ("개인택시 8,000원 승인", "교통"),
                             ("동네서점 12,000원 결제", "교육"), ("푸른약국 4,000원 결제", "의료"), ("별빛시네마 14,000원 결제", "여가")] {
            receive(text)
            XCTAssertEqual(data.entries.last?.categoryID, category(name), text)
        }
        receive("이름모를곳 1,000원 결제")
        XCTAssertNil(data.entries.last?.categoryID, "모르는 가게는 억지로 넣지 않는다")
        receive("홍길동님에게 1,500원을 보냈어요")
        XCTAssertNil(data.entries.last?.categoryID)
        // 통장이 출금으로 알려도 아는 가게면 결제다.
        receive("다라뱅크\n출금 6,000원\n동네카페")
        XCTAssertEqual(data.entries.last?.trade, .payment)
    }

    func testMyChoiceBeatsGuess() {
        receive("동네카페 역삼점 5,500원 결제")
        let study = category("교육")
        data.edit([data.entries[0].id], .category(study))
        receive("동네카페 강남점 6,500원 결제")
        XCTAssertEqual(data.entries[1].categoryID, study, "지점이 달라도 직접 고른 분류를 따른다")
        let index = data.categories.firstIndex { $0.name == "여가" }!
        data.categories[index].keywords = "이름모를, 만화"
        receive("이름모를곳 1,000원 결제")
        XCTAssertEqual(data.entries[2].categoryID, data.categories[index].id)
        data.removeCategory(study)
        receive("동네카페 7,500원 결제")
        XCTAssertEqual(data.entries[3].categoryID, category("카페"), "지운 분류로 넣지 않는다")
    }

    func testInboxKeepsTypeAndChosenCategory() {
        receive("다라뱅크\n예시카드 출금 320,000원")
        var bill = data
        bill.resolve(bill.inbox[0].id, as: .cardBill)
        XCTAssertEqual(bill.entries[0].trade, .cardBill)
        data.resolve(data.inbox[0].id, as: .record, category: .some(category("쇼핑")))
        XCTAssertEqual(data.entries[0].categoryID, category("쇼핑"))
        XCTAssertEqual(data.entries[0].trade, .withdrawal)
        XCTAssertEqual(BudgetEngine(data: data).summary(at: now).spent, 320_000)
    }

    // MARK: 여러 개 고치기

    func testBulkEditing() {
        receive("동네카페에서 5,500원 결제")
        receive("홍길동님이 30,000원을 보냈어요")
        receive("홍길동님에게 7,000원을 보냈어요")
        data.entries.append(LedgerEntry(date: now, kind: .expense, amount: 1_000, merchant: "직접 적음"))
        let all = Set(data.entries.map(\.id)), fun = category("여가")
        func spent() -> Int { BudgetEngine(data: data).summary(at: now).spent }

        XCTAssertEqual(data.edit(all, .category(fun)), 3, "입금에는 분류가 없다")
        XCTAssertEqual(data.entries.map(\.categoryID), [fun, nil, fun, fun])
        XCTAssertEqual(data.edit(all, .counting(.exclude)), 4)
        XCTAssertEqual(spent(), 0)
        data.edit(all, .counting(.auto))
        XCTAssertEqual(spent(), 13_500)
        data.edit([data.entries[2].id], .type(.move))
        XCTAssertEqual(data.entries[2].trade, .move)
        XCTAssertNil(data.entries[2].categoryID)
        XCTAssertEqual(spent(), 6_500)
        data.edit(all, .account(data.accounts[1].id))
        XCTAssertEqual(Set(data.entries.map(\.accountID)), [data.accounts[1].id])
    }

    func testBulkAccountChangeKeepsVoucherMath() {
        let voucher = data.accounts[3].id
        data.fixVoucher(voucher, to: 100_000, as: .charged, at: now)
        receive("한빛 반찬가게에서 20,000원 결제")
        let id = data.entries[1].id
        data.edit([id], .account(voucher))
        XCTAssertEqual(data.entries[1].amount, 18_000)
        XCTAssertEqual(data.voucherBalance(voucher).face, 80_000)
        XCTAssertEqual(data.edit([data.entries[0].id], .account(voucher)), 0, "충전은 상품권에서 나갈 수 없다")
        data.edit([id], .type(.move))
        XCTAssertEqual(data.entries[1].amount, 20_000)
        XCTAssertEqual(data.voucherBalance(voucher).face, 100_000)
        XCTAssertEqual(data.entries[1].trade, .move)
        data.edit([data.entries[0].id], .type(.payment))
        XCTAssertNil(data.entries[0].chargeTo)
        XCTAssertEqual(data.voucherBalance(voucher).face, 0)
    }

    func testTypeSurvivesBackup() throws {
        receive("홍길동님에게 7,000원을 보냈어요")
        let copy = try LedgerFile.decode(LedgerFile.encode(data))
        XCTAssertEqual(copy.entries.map(\.trade), [.sent])
    }
}
