import SwiftUI
import WidgetKit
import XCTest
@testable import Budget

@MainActor
final class PigTests: XCTestCase {
    func testMoodAndLevelFollowMoney() {
        XCTAssertEqual(PigMood.forMoney(remaining: 400, total: 800), .happy)
        XCTAssertEqual(PigMood.forMoney(remaining: 96, total: 800), .nervous)
        XCTAssertEqual(PigMood.forMoney(remaining: -1, total: 800), .sad)
        XCTAssertEqual(PigMood.forMoney(remaining: 0, total: 0), .happy, "계획을 넣기 전에는 걱정시키지 않는다")
        XCTAssertEqual(moneyLevel(remaining: 400, total: 800), 0.5)
        XCTAssertEqual(moneyLevel(remaining: 900, total: 800), 1)
        XCTAssertEqual(moneyLevel(remaining: -1, total: 800), 0)
        XCTAssertEqual(moneyLevel(remaining: 10, total: 0), 0)
    }

    /// 자유롭게 쓸 돈 80만 원에서 spent 만큼 쓴 달.
    private func month(spent: Int) -> BudgetSummary {
        let now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12))!
        var data = LedgerData.starter()
        data.incomes = [PlanItem(name: "월급", amount: 800_000, day: 1, start: .distantPast)]
        data.settings.dailyBudget = 100_000
        if spent > 0 { data.entries = [LedgerEntry(date: now, kind: .expense, amount: spent, merchant: "마트")] }
        return BudgetEngine(data: data).summary(at: now)
    }

    private func result(_ flow: AutoResult.Flow, _ amount: Int?) -> AutoResult {
        AutoResult(status: .recorded, title: "마트", amount: amount, flow: flow, note: "")
    }

    func testCoinLeavesOnExpenseAndEntersOnRefund() {
        let out = PaymentAttributes.steps(result(.out, 80_000), before: month(spent: 0), after: month(spent: 80_000))
        XCTAssertEqual(out.map(\.coin), [.above, .gone])
        XCTAssertEqual(out.map(\.level), [1, 0.9])
        XCTAssertEqual(out.last?.amount, "-80,000원")
        XCTAssertEqual(out.last?.daily, "오늘 20,000원 남음")
        XCTAssertNotEqual(out[0].opening, out[0], "내용이 같으면 아일랜드가 펼쳐지지 않을 수 있다")
        let back = PaymentAttributes.steps(result(.into, 80_000), before: month(spent: 80_000), after: month(spent: 0))
        XCTAssertEqual(back.map(\.coin), [.above, .inside])
        XCTAssertEqual(back.last?.amount, "+80,000원")
        let unread = PaymentAttributes.steps(result(.none, nil), before: month(spent: 0), after: month(spent: 0))
        XCTAssertEqual(unread.map(\.amount), ["금액 못 읽음"], "확실하지 않으면 동전을 움직이지 않는다")
    }

    func testWidgetUsesRealLedger() {
        let snapshot = RemainingSnapshot(DemoData.make(), at: Date())
        XCTAssertEqual(snapshot.remaining, 500_000)
        XCTAssertEqual(snapshot.total, 800_000)
        XCTAssertFalse(snapshot.isEmpty)
        XCTAssertTrue(RemainingSnapshot(LedgerData.starter(), at: Date()).isEmpty)
    }

    /// 실제 화면 코드로 그린 그림을 남겨 눈으로 확인한다.
    func testPictures() throws {
        func box(_ snapshot: RemainingSnapshot?, _ family: WidgetFamily, _ w: CGFloat, _ h: CGFloat,
                 color: Bool = true) -> some View {
            RemainingContent(snapshot: snapshot, family: family, fullColor: color)
                .padding(family == .accessoryRectangular ? 0 : 16).frame(width: w, height: h)
                .background(color ? Color.white : .gray, in: RoundedRectangle(cornerRadius: 24))
        }
        func money(_ left: Int, _ daily: Int? = nil) -> RemainingSnapshot {
            RemainingSnapshot(remaining: left, total: 800_000, dailyLeft: daily)
        }
        let steps = PaymentAttributes.steps(
            result(.out, 80_000), before: month(spent: 300_000), after: month(spent: 380_000))
        let sheet = VStack(spacing: 16) {
            HStack(spacing: 16) {
                box(money(680_000, 50_000), .systemSmall, 158, 158)
                box(money(96_000), .systemSmall, 158, 158)
                box(money(-24_000, -3_000), .systemSmall, 158, 158)
                box(nil, .systemSmall, 158, 158)
            }
            HStack(spacing: 16) {
                box(money(500_000, 50_000), .systemMedium, 338, 158)
                box(money(500_000, 50_000), .accessoryRectangular, 172, 76, color: false).foregroundStyle(.white)
                box(money(-24_000), .accessoryRectangular, 172, 76, color: false).foregroundStyle(.white)
            }
            ForEach(Array(([steps[0].opening] + steps).enumerated()), id: \.offset) { _, step in
                HStack(spacing: 16) {
                    PaymentRow(state: step).padding().frame(width: 371)
                        .background(.black, in: RoundedRectangle(cornerRadius: 40))
                    PaymentWatchRow(state: step).padding(8).frame(width: 184, height: 76)
                        .background(Color(white: 0.15), in: RoundedRectangle(cornerRadius: 20))
                }
                .environment(\.colorScheme, .dark)
            }
        }
        .padding(24).background(Color(red: 0.75, green: 0.84, blue: 0.94))
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let attachment = XCTAttachment(image: try XCTUnwrap(renderer.uiImage))
        attachment.name = "p-pig"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
