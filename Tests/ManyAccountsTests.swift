import XCTest
@testable import Budget

/// 여러 은행의 카드·통장을 한데 모아 보는 앱의 알림을 구별하는지 본다. 이름과 번호, 금액은 모두 지어냈다.
final class ManyAccountsTests: XCTestCase {
    private let hub = "com.example.hub", bank = "com.example.bank"
    private var data = LedgerData.starter()
    private var now = Date()
    private var id: [String: UUID] = [:]

    override func setUp() {
        data = LedgerData.starter()
        data.accounts = [Account(name: "한빛"), Account(name: "한빛카드"), Account(name: "다라통장"), Account(name: "여행통장"),
                         Account(name: "새싹카드")]
        data.accounts[0].keywords = "1111"
        data.accounts[1].keywords = "2222"
        data.accounts[2].keywords = "3333"
        id = Dictionary(uniqueKeysWithValues: data.accounts.map { ($0.name, $0.id) })
        for name in ["한빛", "한빛카드", "다라통장", "여행통장"] { data.toggle(app: hub, id[name]!) }
        now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 12))!
    }

    private func notice(_ text: String, _ app: String? = nil, after minutes: Double = 30) -> AutoResult {
        now += minutes * 60
        return data.receive(text, app: app ?? hub, at: now)
    }

    func testFindsTheRightOne() {
        for (text, name) in [
            ("한빛카드\n동네식당 5,000원 결제", "한빛카드"),
            ("결제 완료\n한빛카드로 동네식당에서 5,000원 결제했어요", "한빛카드"),
            ("카드 결제\n동네식당 5,000원 | 카드(2222)", "한빛카드"),
            ("카드 승인\n*2222 동네식당 5,000원 승인", "한빛카드"),
            ("한빛 출금\n동네식당 5,000원 출금", "한빛"),
            ("다라 통장 (3333)\n출금 5,000원 | 동네식당", "다라통장"),
            ("출금 알림\n여행통장에서 5,000원 출금 | 동네식당", "여행통장"),
            // 번호가 이름보다 확실하다.
            ("한빛\n입출금통장(3333) 출금 5,000원 | 동네식당", "다라통장"),
            // 이 앱에 잇지 않았어도 제목에 분명히 적혀 있으면 그 카드다.
            ("새싹카드\n동네식당 5,000원 결제", "새싹카드"),
        ] {
            setUp()
            XCTAssertEqual(notice(text).status, .recorded, text)
            XCTAssertEqual(data.entries.last?.accountID, id[name], text)
            XCTAssertEqual(data.entries.last?.amount, 5_000, text)
        }
    }

    /// 돈을 받는 통장을 돈이 나간 통장으로 잘못 알면 안 된다.
    func testSenderIsNotReceiver() {
        for text in ["이체 완료\n한빛에서 다라통장으로 40,000원 이체", "이체 완료\n한빛 → 다라통장 40,000원 이체",
                     "한빛 (1111)\n다라통장(3333)으로 40,000원 이체"] {
            setUp()
            _ = notice(text)
            let used = data.entries.last?.accountID ?? data.inbox.last?.accountID
            XCTAssertEqual(used, id["한빛"], text)
        }
        setUp()
        XCTAssertEqual(notice("이체 완료\n다라통장으로 40,000원 이체").status, .needsCheck, "보낸 통장을 모른다")
        XCTAssertEqual(data.inbox.last?.reason, .account)
    }

    func testAsksWhenItCannotTell() {
        for text in ["결제 완료\n동네식당에서 5,000원 결제했어요", "카드 승인\n카드(9999) 동네식당 5,000원 승인",
                     "한빛카드(9999)\n동네식당 5,000원 결제"] {
            setUp()
            XCTAssertEqual(notice(text).status, .needsCheck, text)
            XCTAssertEqual(data.inbox.last?.reason, .account, text)
            XCTAssertTrue(data.entries.isEmpty, text)
            data.resolve(data.inbox[0].id, as: .from(id["다라통장"]!))
            XCTAssertEqual(data.entries.map(\.accountID), [id["다라통장"]], text)
        }
        // 통장 하나만 이어 둔 앱에서 다른 끝번호가 오면 그 통장으로 넘겨짚지 않는다.
        setUp()
        data.toggle(app: bank, id["다라통장"]!)
        XCTAssertEqual(notice("입출금통장 (3333)\n출금 5,000원 | 동네식당", bank).status, .recorded)
        XCTAssertEqual(notice("입출금통장 (7777)\n출금 6,000원 | 동네빵집", bank).status, .needsCheck)
        XCTAssertEqual(data.inbox.last?.reason, .account)
        XCTAssertEqual(notice("동네꽃집에서 7,000원 결제했어요", bank).status, .recorded, "번호가 없으면 이어 둔 통장이다")
        XCTAssertEqual(data.entries.last?.accountID, id["다라통장"])
    }

    /// 은행 앱과 모아 보는 앱이 같은 결제를 알리면 하나로, 정말 두 번이면 묻는다.
    func testHubAndBankTellTheSamePayment() throws {
        data.toggle(app: bank, id["한빛카드"]!)
        let first = "한빛카드 (2222)\n동네식당 5,000원 결제", second = "결제 완료\n한빛카드로 동네식당에서 5,000원 결제했어요"
        _ = notice(first, bank)
        XCTAssertEqual(notice(second, hub, after: 1).status, .recorded)
        XCTAssertEqual(data.entries.count, 1)
        XCTAssertTrue(data.inbox.isEmpty)
        XCTAssertEqual(try LedgerFile.decode(try LedgerFile.encode(data)).entries, data.entries)
        XCTAssertEqual(notice(second, hub, after: 1).status, .needsCheck, "같은 앱이 또 알리면 묻는다")
        XCTAssertEqual(data.entries.count, 1)
    }

    /// 매달 넣는 돈은 보낸 통장이 안 적혀 있어도 고정 지출로 알아본다.
    func testMonthlyTransferFromHub() {
        data.fixed = [PlanItem(name: "여행통장", amount: 100_000, day: 15, start: now)]
        XCTAssertEqual(notice("이체 완료\n여행통장으로 100,000원 이체했어요").status, .recorded)
        XCTAssertEqual(data.entries.last?.planID, data.fixed[0].id)
        XCTAssertTrue(data.inbox.isEmpty)
        XCTAssertEqual(notice("이체 완료\n여행통장으로 100,000원 이체했어요").status, .needsCheck, "이번 달 몫은 이미 나갔다")
    }
}
