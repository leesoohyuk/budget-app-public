import ActivityKit
import SwiftUI
import WidgetKit

@main
struct BudgetWidgets: WidgetBundle {
    var body: some Widget {
        RemainingWidget()
        PaymentLiveActivity()
    }
}

struct RemainingEntry: TimelineEntry {
    var date: Date
    var snapshot: RemainingSnapshot?
}

struct RemainingProvider: TimelineProvider {
    private let example = RemainingSnapshot(remaining: 500_000, total: 800_000, dailyLeft: 50_000, weeklyLeft: 300_000)

    func placeholder(in context: Context) -> RemainingEntry { RemainingEntry(date: .now, snapshot: example) }

    func getSnapshot(in context: Context, completion: @escaping (RemainingEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entries(from: .now)[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RemainingEntry>) -> Void) {
        let entries = entries(from: .now)
        // 읽지 못했으면(재부팅 직후 등) 조금 뒤 다시 읽는다.
        let retry = entries[0].snapshot == nil
        completion(Timeline(entries: entries, policy: retry ? .after(.now.addingTimeInterval(900)) : .atEnd))
    }

    /// 지금과 앞으로 이틀의 자정. 날이 바뀌면 하루 예산과 달이 새로 계산된다.
    private func entries(from now: Date) -> [RemainingEntry] {
        guard let folder = SharedFolder.url,
              let raw = try? Data(contentsOf: folder.appendingPathComponent(LedgerFile.name)),
              let data = try? LedgerFile.decode(raw) else { return [RemainingEntry(date: now, snapshot: nil)] }
        let today = Calendar.current.startOfDay(for: now)
        let midnights = (1...2).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
        return ([now] + midnights).map { RemainingEntry(date: $0, snapshot: RemainingSnapshot(data, at: $0)) }
    }
}

struct RemainingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    var entry: RemainingEntry

    var body: some View {
        RemainingContent(snapshot: entry.snapshot, family: family, fullColor: mode == .fullColor)
            .containerBackground(.background, for: .widget)
    }
}

struct RemainingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Remaining", provider: RemainingProvider()) { RemainingWidgetView(entry: $0) }
            .configurationDisplayName("남은 돈")
            .description("이번 달에 남은 돈만큼 돼지 저금통이 차 있습니다.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct PaymentActivityView: View {
    @Environment(\.activityFamily) private var family
    var state: PaymentAttributes.ContentState

    var body: some View {
        if family == .small {
            PaymentWatchRow(state: state).padding(8)
        } else {
            PaymentRow(state: state).padding()
        }
    }
}

struct PaymentLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PaymentAttributes.self) { context in
            PaymentActivityView(state: context.state)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    PaymentRow(state: context.state).padding(.horizontal, 4)
                }
            } compactLeading: {
                PigView(size: 27, level: context.state.level, mood: context.state.mood,
                        coin: context.state.coin, tight: true)
            } compactTrailing: {
                Text(context.state.amount.isEmpty ? context.state.remaining : context.state.amount)
                    .font(.caption2.bold()).monospacedDigit()
            } minimal: {
                PigView(size: 24, level: context.state.level, mood: context.state.mood,
                        coin: context.state.coin, tight: true)
            }
        }
        .supplementalActivityFamilies([.small])
    }
}
