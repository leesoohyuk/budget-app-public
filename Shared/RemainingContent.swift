import SwiftUI
import WidgetKit

/// 위젯이 보여줄 값. 가계부 파일에서 직접 계산한다.
struct RemainingSnapshot {
    var remaining: Int
    var total: Int
    var dailyLeft: Int?
    var weeklyLeft: Int?
    /// 수입이 하나도 없으면 금액 대신 안내를 보여준다.
    var isEmpty = false

    init(remaining: Int, total: Int, dailyLeft: Int? = nil, weeklyLeft: Int? = nil, isEmpty: Bool = false) {
        self.remaining = remaining
        self.total = total
        self.dailyLeft = dailyLeft
        self.weeklyLeft = weeklyLeft
        self.isEmpty = isEmpty
    }

    init(_ data: LedgerData, at date: Date) {
        let summary = BudgetEngine(data: data).summary(at: date)
        self.init(remaining: summary.remaining, total: summary.free, dailyLeft: summary.dailyLeft, weeklyLeft: summary.weeklyLeft,
                  isEmpty: summary.income == 0 && summary.spent == 0)
    }

    var dailyText: String? { dailyLeft.map { "오늘 " + leftText($0) } }
    var weeklyText: String? { weeklyLeft.map { "이번 주 " + leftText($0) } }
}

struct RemainingContent: View {
    /// nil 이면 가계부를 읽지 못한 것이다.
    var snapshot: RemainingSnapshot?
    var family: WidgetFamily
    var fullColor = true

    var body: some View {
        if family == .accessoryRectangular {
            HStack(spacing: 6) {
                pig(44)
                texts
                Spacer(minLength: 0)
            }
        } else if family == .systemMedium {
            HStack(spacing: 16) {
                pig(112)
                texts
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                pig(62).frame(maxWidth: .infinity, alignment: .trailing)
                Spacer(minLength: 0)
                texts
            }
        }
    }

    private func pig(_ size: CGFloat) -> some View {
        let left = snapshot?.remaining ?? 0, total = snapshot?.total ?? 0
        return PigView(size: size, level: moneyLevel(remaining: left, total: total),
                       mood: .forMoney(remaining: left, total: total), lineArt: !fullColor)
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("이번 달 남은 돈").font(.caption2).foregroundStyle(.secondary)
            if let snapshot, !snapshot.isEmpty {
                Text(won(snapshot.remaining))
                    .font(family == .systemMedium ? .title2.bold() : .headline)
                    .foregroundStyle(snapshot.remaining < 0 && fullColor ? Color.red : .primary)
                    .contentTransition(.numericText()).privacySensitive()
                if let daily = snapshot.dailyText {
                    Text(daily).font(.caption2).foregroundStyle(.secondary).privacySensitive()
                }
                if family == .systemMedium, let weekly = snapshot.weeklyText {
                    Text(weekly).font(.caption2).foregroundStyle(.secondary).privacySensitive()
                }
            } else {
                Text(snapshot == nil ? "앱을 한 번 열어 주세요" : "수입을 넣어 주세요").font(.caption.bold())
            }
        }
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
    }
}
