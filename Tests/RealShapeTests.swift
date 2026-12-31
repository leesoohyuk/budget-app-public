import XCTest
@testable import Budget

/// 실제 앱의 알림과 줄 모양이 같은 글. 은행, 가게, 사람 이름과 금액은 모두 지어냈다.
final class RealShapeTests: XCTestCase {
    private let hub = "com.example.hub", pay = "com.example.pay"
    private var data = LedgerData.starter()
    private var now = Date()
    private var main = UUID(), card = UUID(), dating = UUID()

    override func setUp() {
        data = LedgerData.starter()
        data.accounts = [Account(name: "가나뱅크"), Account(name: "HB 우리동네카드"), Account(name: "데이트통장")]
        (main, card, dating) = (data.accounts[0].id, data.accounts[1].id, data.accounts[2].id)
        data.toggle(app: hub, main)
        data.toggle(app: hub, card)
        now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 12))!
    }

    private func notice(_ text: String, _ app: String? = nil) -> AutoResult {
        now += 1_800
        return data.receive(text, app: app ?? hub, at: now)
    }

    func testPayments() {
        for (text, amount, merchant, account) in [
            ("가나뱅크카드 결제\n100원 캐시백\n3,000원 결제 | 편의점25 나눔점 잔액 512,340원(가나뱅크 체크카드)", 3_000, "편의점25 나눔점", main),
            ("가나뱅크카드 결제\n6,800원 결제\n가나뱅크 체크카드 | 시외버스 승차권 잔액 515,340원", 6_800, "시외버스 승차권", main),
            ("입출금\n24,000원 출금 | 내 가나뱅크 통장 → 김하늘", 24_000, "김하늘", main),
            ("가나페이\n8,250원 결제 완료\nHB 우리동네카드_체크 · game-shop\n보너스 포인트 적립 가능", 8_250, "game-shop", card),
        ] {
            let result = notice(text)
            XCTAssertEqual(result.status, .recorded, "\(text) \(result.note)")
            XCTAssertEqual(data.entries.last?.amount, amount, text)
            XCTAssertEqual(data.entries.last?.merchant, merchant, text)
            XCTAssertEqual(data.entries.last?.accountID, account, text)
            XCTAssertEqual(data.entries.last?.kind, .expense, text)
        }
        XCTAssertEqual(data.entries.count, 4)
    }

    func testIncomeWithArrow() {
        XCTAssertEqual(notice("입출금\n24,000원 입금 | 김하늘 → 내 가나뱅크 통장").status, .recorded)
        XCTAssertEqual(data.entries.last?.kind, .income)
        XCTAssertEqual(data.entries.last?.merchant, "김하늘")
        XCTAssertEqual(data.entries.last?.accountID, main)
    }

    /// 등록하지 않은 카드는 다른 통장으로 넘겨짚지 않고 묻는다.
    func testUnknownCardAsks() {
        XCTAssertEqual(notice("가나페이\n8,250원 결제 완료\nHB 모두함께카드_체크 · game-shop\n보너스 포인트 적립 가능").status, .needsCheck)
        XCTAssertEqual(data.inbox.last?.reason, .account)
        XCTAssertEqual(data.inbox.last?.merchant, "game-shop")
    }

    /// 소식처럼 보여도 돈이 움직였으면 놓치지 않는다.
    func testRealPaymentsAreNotNews() {
        for text in ["가나뱅크카드 결제\n쿠폰 사용 5,000원 결제 완료", "가나뱅크 결제\n혜택 카드 결제 12500", "가나뱅크\n미션 식당 9,000원 결제"] {
            XCTAssertNotEqual(notice(text).status, .ignored, text)
        }
    }

    func testMonthlyTransferWithArrow() {
        data.fixed = [PlanItem(name: "데이트통장", amount: 100_000, day: 10, start: now)]
        XCTAssertEqual(notice("입출금\n100,000원 출금 | 내 가나뱅크 통장 → 데이트통장").status, .recorded)
        XCTAssertEqual(data.entries.last?.planID, data.fixed[0].id)
        XCTAssertEqual(data.entries.last?.accountID, main)
    }

    /// 통장 별명에 띄어쓰기나 그림 문자가 있어도 같은 이름이다. 받은 쪽 은행의 알림까지 와도 한 번만 센다.
    func testMonthlyTransferToNickname() {
        data.rules = [ExclusionRule(accountID: dating, direction: .outgoing, action: .exclude),
                      ExclusionRule(accountID: dating, direction: .incoming, action: .ignore)]
        data.accounts[2].keywords = "1234"
        data.toggle(app: pay, dating)
        for text in ["입출금\n100,000원 출금 | 내 가나뱅크 통장 → 데이트 통장💜", "입출금\n100,000원 출금 | 내 가나뱅크 통장 → 데이트 통장 💜",
                     "송금 완료\n데이트 통장💜으로 100,000원을 보냈어요"] {
            data.entries = []
            data.inbox = []
            data.fixed = [PlanItem(name: "데이트통장", amount: 100_000, day: 10, start: now)]
            XCTAssertEqual(notice(text).status, .recorded, text)
            XCTAssertEqual(data.entries.last?.planID, data.fixed[0].id, text)
            XCTAssertEqual(notice("데이트 통장💜 (1234)\n입금 100,000원 | 홍길동", pay).status, .ignored)
            XCTAssertEqual(data.entries.count, 1, text)
            XCTAssertTrue(data.inbox.isEmpty, text)
        }
    }

    /// 페이 앱은 어느 카드로 냈는지 적지 않는다. 카드가 하나면 그 카드로, 여럿이면 묻는다.
    func testPayWithoutCardName() {
        let text = "결제가 완료되었어요\n주식회사 바람에서 30,000원을 결제했어요."
        data.toggle(app: pay, card)
        XCTAssertEqual(notice(text, pay).status, .recorded)
        XCTAssertEqual(data.entries.last?.accountID, card)
        XCTAssertEqual(data.entries.last?.amount, 30_000)
        XCTAssertTrue(data.entries.last?.merchant.contains("바람") == true, data.entries.last?.merchant ?? "")
        data.toggle(app: pay, main)
        XCTAssertEqual(notice("결제가 완료되었어요\n오름식당 안쪽중앙점에서 11,000원을 결제했어요.", pay).status, .needsCheck)
        XCTAssertEqual(data.choices(for: data.inbox[0]), [.from(main), .from(card), .drop])
        XCTAssertEqual(data.inbox[0].merchant, "오름식당 안쪽중앙점")
    }

    /// 결제 앱이 함께 보내는 광고와 소식은 기록하지도 묻지도 않는다.
    func testNewsIsIgnored() {
        for text in [
            "가나뱅크카드 결제\n소비 복권 3개\n곧 소비 복권이 사라져요. 얼른 긁어보세요.",
            "가나뱅크카드 결제\n소비 복권\n소비 복권 3장 받았어요. 바로 긁어보세요.",
            "주가지수 📉\n지수가 2% 떨어졌어요(5,141.74)",
            "강아지 키우고 간식 받기\n가나페이로 결제하기 보상 도착\n미션 성공 보상으로 사료 10개와 장난감 20개가 도착했다멍!",
            "가나인증서\n게임나라에 가나로 본인 인증해주세요.",
            "가나프라임\n(광고) 가나프라임\n시작하면 방금 쓴 돈에서 1,836원 돌려받아요.\n알림 끄기는 가나 앱 설정에서",
            "소비 분석\n지출 카테고리\n12월에 26만원 쓴 카테고리를 확인해봐요.",
            "가나쇼핑\n(광고) 쇼핑 할인\n추천 상품을 5천원 추가 할인 받아요.",
            "결제\n혹시 배달나라 혜택은 어떠세요?\n최대 5천원 중복 쿠폰\n최근 오픈한 혜택이에요.\n그 외 비밀 혜택이 있어요.",
            "결제\n화장품나라 혜택이 생겼어요\n매장에서 3천원 할인\n그 외 비밀 혜택이 있어요.",
        ] {
            let result = notice(text)
            XCTAssertEqual(result.status, .ignored, "\(text) \(result.amount ?? 0) \(result.note)")
        }
        XCTAssertTrue(data.entries.isEmpty)
        XCTAssertTrue(data.inbox.isEmpty)
    }
}
