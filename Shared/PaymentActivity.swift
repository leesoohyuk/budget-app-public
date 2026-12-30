import ActivityKit
import SwiftUI

/// 다이나믹 아일랜드에 전달하는 값. 공유 폴더를 거치지 않는다.
struct PaymentAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var amount: String
        var remaining: String
        /// 오늘 쓸 수 있는 돈. 수입도 한도도 없으면 없다.
        var daily: String?
        var level: Double
        var mood: PigMood
        var coin = CoinPlace.inside

        /// 이 결제를 알리기 직전의 모습. 동전은 몸속에 있고 금액은 비어 있다.
        var opening: ContentState {
            var state = self
            state.title = ""
            state.amount = ""
            state.coin = .inside
            return state
        }
    }

    /// 결제를 알리는 모습부터 마지막 모습까지. 앞에서부터 차례로 보여주면 움직이는 것처럼 보인다.
    static func steps(_ result: AutoResult, before: BudgetSummary, after: BudgetSummary) -> [ContentState] {
        func state(_ summary: BudgetSummary, _ coin: CoinPlace) -> ContentState {
            let sign = switch result.flow {
            case .out: "-"
            case .into: "+"
            case .none: ""
            }
            return ContentState(
                title: result.title, amount: result.amount.map { sign + won($0) } ?? "금액 못 읽음",
                remaining: won(summary.remaining), daily: summary.dailyText,
                level: moneyLevel(remaining: summary.remaining, total: summary.free),
                mood: .forMoney(remaining: summary.remaining, total: summary.free), coin: coin)
        }
        switch result.flow {
        case .out: return [state(before, .above), state(after, .gone)]
        // 들어온 돈은 반대로 동전이 위에서 들어간다.
        case .into: return [state(before, .above), state(after, .inside)]
        case .none: return [state(after, .inside)]
        }
    }
}

/// 아일랜드를 길게 눌렀을 때와 잠금 화면에 같이 쓰는 한 줄.
struct PaymentRow: View {
    var state: PaymentAttributes.ContentState
    var pigSize: CGFloat = 76

    var body: some View {
        HStack(spacing: 14) {
            PigView(size: pigSize, level: state.level, mood: state.mood, coin: state.coin)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.title).font(.caption).foregroundStyle(.secondary)
                Text(state.amount).font(.title3.bold())
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text("남은 돈").font(.caption).foregroundStyle(.secondary)
                Text(state.remaining).font(.title3.bold()).contentTransition(.numericText())
                if let daily = state.daily { Text(daily).font(.caption2).foregroundStyle(.secondary) }
            }
        }
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
    }
}

/// 애플 워치 스마트 스택에 나오는 작은 모습.
struct PaymentWatchRow: View {
    var state: PaymentAttributes.ContentState

    var body: some View {
        HStack(spacing: 8) {
            PigView(size: 48, level: state.level, mood: state.mood, coin: state.coin, tight: true)
            VStack(alignment: .leading, spacing: 1) {
                Text(state.amount.isEmpty ? "결제" : state.amount).font(.headline)
                Text("남은 돈 \(state.remaining)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
    }
}
