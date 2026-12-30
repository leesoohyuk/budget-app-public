import SwiftUI

struct HomeView: View {
    private let openInbox: () -> Void
    @Environment(LedgerStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date()
    @State private var adding = false
    @State private var editing: LedgerEntry?

    init(openInbox: @escaping () -> Void) { self.openInbox = openInbox }

    var body: some View {
        let summary = store.engine.summary(at: now)
        NavigationStack {
            List {
                Section { header(summary) }
                if let expiration = InstallInfo.current.expiration, ExpiryReminder.isSoon(expiration, now: now) {
                    Section {
                        Label("앱이 \(ExpiryReminder.text(expiration))에 만료됩니다. PC를 켜고 같은 Wi-Fi에 연결해 주세요.",
                              systemImage: "clock.badge.exclamationmark")
                    }
                }
                if !store.data.inbox.isEmpty {
                    Section {
                        Button(action: openInbox) {
                            Label("확인할 알림 \(store.data.inbox.count)개", systemImage: "tray.full")
                        }
                    } footer: { Text("확인하기 전에는 합계에 들어가지 않습니다.") }
                }
                if !store.data.newApps.isEmpty {
                    Section {
                        NavigationLink { ShortcutSetupView() } label: {
                            Label("새 앱 \(store.data.newApps.count)개의 카드·통장 고르기", systemImage: "app.badge")
                        }
                    }
                }
                if store.data.incomes.isEmpty && summary.extraIncome == 0 {
                    Section {
                        Label("‘계획’에서 이번 달 수입을 넣으면 쓸 수 있는 돈을 계산합니다.", systemImage: "info.circle")
                            .foregroundStyle(.secondary)
                    }
                }
                Section("이번 달 계산") {
                    MoneyRow(title: "수입", amount: summary.income)
                    MoneyRow(title: "고정 지출", amount: -summary.fixedTotal)
                    if summary.savings > 0 { MoneyRow(title: "저축", amount: -summary.savings) }
                    MoneyRow(title: "자유롭게 쓸 돈", amount: summary.free, strong: true)
                    MoneyRow(title: "쓴 돈", amount: -summary.spent)
                }
                categories(summary)
                let vouchers = store.data.accounts.filter { account in
                    account.isPrepaid && store.data.entries.contains { $0.accountID == account.id || $0.chargeTo == account.id }
                }
                if !vouchers.isEmpty {
                    Section {
                        ForEach(vouchers) { MoneyRow(title: $0.name, amount: store.data.voucherBalance($0.id).face) }
                    } header: { Text("상품권 잔액") } footer: {
                        Text("충전은 아직 쓴 돈이 아닙니다. 가게에서 쓸 때 할인받고 실제로 낸 만큼만 지출로 셉니다.")
                    }
                }
                let waiting = summary.fixed.filter { $0.actual == nil }
                if !waiting.isEmpty {
                    Section("아직 안 나간 고정 지출") {
                        ForEach(waiting) { status in
                            HStack {
                                Text(status.item.name)
                                Text(status.date.shortDay).font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Text(won(status.amount)).monospacedDigit()
                            }
                        }
                    }
                }
                Section("최근 거래") {
                    let recent = store.data.entries.sorted { $0.date > $1.date }.prefix(5)
                    if recent.isEmpty { Text("아직 거래가 없습니다.").foregroundStyle(.secondary) }
                    ForEach(recent) { entry in
                        Button { editing = entry } label: { EntryRow(entry: entry) }.buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("가계부")
            .toolbar {
                Button("거래 추가", systemImage: "plus") { adding = true }.accessibilityIdentifier("addEntry")
            }
            .sheet(isPresented: $adding) { EntryEditor(entry: nil) }
            .sheet(item: $editing) { EntryEditor(entry: $0) }
        }
        .onAppear { now = Date() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { now = Date() } }
        .onChange(of: store.data) { now = Date() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            now = Date()
        }
    }

    private func header(_ summary: BudgetSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("이번 달 남은 돈").foregroundStyle(.secondary)
            Text(won(summary.remaining))
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
                .foregroundStyle(summary.remaining < 0 ? Color.red : .primary)
                .accessibilityIdentifier("remaining")
            if summary.free > 0 {
                ProgressView(value: min(1, max(0, Double(summary.spent) / Double(summary.free))))
                    .tint(summary.remaining < 0 ? .red : .accentColor)
                    .accessibilityLabel("쓴 비율")
            }
            Text("이번 달 \(summary.daysLeft)일 남음").font(.subheadline).foregroundStyle(.secondary)
            if summary.dailyLeft != nil || summary.weeklyLeft != nil {
                HStack(alignment: .top, spacing: 10) {
                    allowance("오늘", summary.dailyLeft, summary.dailyAllowance, summary.todaySpent, id: "dailyLeft")
                    allowance("이번 주", summary.weeklyLeft, summary.weeklyAllowance, summary.weekSpent, id: "weeklyLeft")
                }
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 4)
    }

    /// 하루나 1주일에 쓸 수 있는 돈 한 칸.
    @ViewBuilder
    private func allowance(_ title: String, _ left: Int?, _ total: Int?, _ spent: Int, id: String) -> some View {
        if let left, let total {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(leftText(left)).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(left < 0 ? Color.red : .primary)
                    .accessibilityIdentifier(id)
                Text("\(won(max(0, total))) 중 \(won(spent)) 씀").font(.caption2).monospacedDigit()
                    .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background((left < 0 ? Color.red : .accentColor).opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    @ViewBuilder
    private func categories(_ summary: BudgetSummary) -> some View {
        let shown = summary.categories.filter { $0.budget != nil || $0.spent != 0 }
        if !shown.isEmpty || summary.uncategorized != 0 {
            Section("분류별") {
                ForEach(shown) { status in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label {
                                Text(status.category.name)
                            } icon: {
                                Image(systemName: status.category.symbol).foregroundStyle(store.data.color(of: status.id))
                            }
                            Spacer()
                            if let budget = status.budget {
                                Text("\(won(status.spent)) / \(won(budget))")
                                    .foregroundStyle(status.spent > budget ? Color.red : .secondary)
                            } else {
                                Text(won(status.spent)).foregroundStyle(.secondary)
                            }
                        }
                        .font(.subheadline).monospacedDigit()
                        if let budget = status.budget, budget > 0 {
                            ProgressView(value: min(1, max(0, Double(status.spent) / Double(budget))))
                                .tint(status.spent > budget ? .red : .accentColor)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                if summary.uncategorized != 0 { MoneyRow(title: "미분류", amount: summary.uncategorized) }
            }
        }
    }
}
