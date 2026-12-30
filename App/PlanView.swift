import SwiftUI

enum PlanKind { case income, fixed }

struct PlanDraft: Identifiable {
    var kind: PlanKind
    var item: PlanItem?
    let id = UUID()
}

struct PlanView: View {
    @Environment(LedgerStore.self) private var store
    @State private var plan: PlanDraft?
    @State private var category: CategoryDraft?
    @State private var editingGoals = false

    var body: some View {
        let summary = store.engine.summary(at: Date())
        NavigationStack {
            List {
                items("수입", .income, store.data.incomes, summary.incomes, add: "수입 추가")
                items("고정 지출", .fixed, store.data.fixed, summary.fixed, add: "고정 지출 추가")
                Section {
                    Button { editingGoals = true } label: {
                        VStack(spacing: 10) {
                            row("저축", store.data.settings.savings == 0 ? "안 정함" : won(store.data.settings.savings))
                            row("하루 한도", store.data.settings.dailyBudget == 0 ? "제한 없음" : won(store.data.settings.dailyBudget))
                            row("1주일 한도", store.data.settings.weeklyBudget == 0 ? "제한 없음" : won(store.data.settings.weeklyBudget))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("goals")
                } header: { Text("저축과 한도") } footer: {
                    if let daily = summary.dailyAllowance, let weekly = summary.weeklyAllowance {
                        Text("지금은 오늘 \(won(daily)), 이번 주 \(won(max(0, weekly)))까지 쓸 수 있습니다.")
                    }
                }
                Section {
                    MoneyRow(title: "자유롭게 쓸 돈", amount: summary.free, strong: true)
                    ForEach(summary.categories) { status in
                        Button { category = CategoryDraft(item: status.category) } label: {
                            HStack {
                                Label(status.category.name, systemImage: status.category.symbol)
                                Spacer()
                                if status.category.mode == .percent {
                                    Text("\(status.category.value)%").foregroundStyle(.secondary)
                                }
                                Text(status.budget.map(won) ?? "안 정함").monospacedDigit().foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Button("분류 추가", systemImage: "plus") { category = CategoryDraft(item: nil) }
                } header: { Text("남는 돈 나누기") } footer: {
                    let rest = summary.free - summary.allocated
                    if summary.allocated > 0 {
                        Text(rest >= 0 ? "아직 나누지 않은 돈 \(won(rest))" : "쓸 돈보다 \(won(-rest)) 더 나눴습니다.")
                            .foregroundStyle(rest < 0 ? Color.red : .secondary)
                    }
                }
            }
            .navigationTitle("계획")
            .sheet(item: $plan) { PlanEditor(draft: $0) }
            .sheet(item: $category) { CategoryEditor(draft: $0) }
            .sheet(isPresented: $editingGoals) { GoalsEditor() }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    private func items(_ title: String, _ kind: PlanKind, _ all: [PlanItem],
                       _ current: [PlanStatus], add: String) -> some View {
        Section(title) {
            ForEach(all) { item in
                let status = current.first { $0.id == item.id }
                Button { plan = PlanDraft(kind: kind, item: item) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                            Text(caption(item, status, kind)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(won(status?.amount ?? item.amount)).monospacedDigit()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button(add, systemImage: "plus") { plan = PlanDraft(kind: kind, item: nil) }
        }
    }

    private func caption(_ item: PlanItem, _ status: PlanStatus?, _ kind: PlanKind) -> String {
        let when = item.repeats ? "매달 \(item.day)일" : item.start.shortDay
        guard let status else { return when + " · 이번 달 해당 없음" }
        if status.actual != nil { return when + (kind == .income ? " · 받음" : " · 나감") }
        return when + " · 예정"
    }
}

struct PlanEditor: View {
    @Environment(LedgerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var item: PlanItem
    @State private var hasEnd: Bool
    @State private var end: Date
    @State private var confirmDelete = false
    private let kind: PlanKind
    private let isNew: Bool

    init(draft: PlanDraft) {
        let today = Date()
        kind = draft.kind
        isNew = draft.item == nil
        _item = State(initialValue: draft.item ?? PlanItem(
            name: "", amount: 0, day: Calendar.current.component(.day, from: today), start: today))
        _hasEnd = State(initialValue: draft.item?.end != nil)
        _end = State(initialValue: draft.item?.end ?? today)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(kind == .income ? "이름 (예: 월급, 용돈)" : "이름 (예: 월세, 통신비)", text: $item.name)
                        .accessibilityIdentifier("planName")
                    HStack {
                        Text("금액")
                        AmountField(value: $item.amount, id: "planAmount")
                    }
                }
                Section {
                    Toggle("매달 반복", isOn: $item.repeats)
                    if item.repeats {
                        Picker(kind == .income ? "받는 날" : "나가는 날", selection: $item.day) {
                            ForEach(1...31, id: \.self) { Text("\($0)일").tag($0) }
                        }
                        Toggle("끝나는 날 정하기", isOn: $hasEnd)
                        if hasEnd { DatePicker("끝나는 날", selection: $end, displayedComponents: .date) }
                    } else {
                        DatePicker("날짜", selection: $item.start, displayedComponents: .date)
                    }
                    Picker("카드·통장", selection: $item.accountID) {
                        Text("안 정함").tag(UUID?.none)
                        ForEach(store.data.accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                } footer: {
                    if item.repeats && item.day > 28 { Text("그 날이 없는 달은 말일로 계산합니다.") }
                }
                if !isNew {
                    DeleteRow("지우기") { confirmDelete = true }
                        .ask("‘\(item.name)’을 지울까요?", detail: "연결된 거래는 남고 일반 거래로 계산됩니다.", isPresented: $confirmDelete) {
                            store.update { $0.removePlan(item.id) }
                            dismiss()
                        }
                }
            }
            .editorSheet(changed: isNew ? item.amount != 0 || !trimmedName.isEmpty : edited)
            .navigationTitle(kind == .income ? "수입" : "고정 지출")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") { save() }
                        .disabled(item.amount == 0 || trimmedName.isEmpty).accessibilityIdentifier("savePlan")
                }
            }
        }
    }

    private var trimmedName: String { item.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var edited: Bool {
        guard let saved = (store.data.incomes + store.data.fixed).first(where: { $0.id == item.id }) else { return true }
        return item != saved || hasEnd != (saved.end != nil) || (hasEnd && saved.end != end)
    }

    private func save() {
        var next = item
        next.name = trimmedName
        // 끝나는 날 당일까지 포함한다.
        next.end = item.repeats && hasEnd ? Calendar.current.startOfDay(for: end).addingTimeInterval(86_399) : nil
        store.update { data in
            func put(_ list: inout [PlanItem]) {
                if let index = list.firstIndex(where: { $0.id == next.id }) { list[index] = next } else { list.append(next) }
            }
            if kind == .income { put(&data.incomes) } else { put(&data.fixed) }
        }
        if store.problem == nil { dismiss() }
    }
}

struct GoalsEditor: View {
    @Environment(LedgerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var savings = 0
    @State private var daily = 0
    @State private var weekly = 0
    @State private var loaded = false

    private var saved: [Int] { [store.data.settings.savings, store.data.settings.dailyBudget, store.data.settings.weeklyBudget] }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledAmount(title: "저축", value: $savings)
                } header: { Text("이번 달에 남길 돈") } footer: {
                    Text("매달 이만큼은 쓰지 않습니다. 나머지를 남은 날로 나눠 하루와 1주일에 쓸 돈을 정합니다.")
                }
                Section {
                    let summary = preview
                    MoneyRow(title: "오늘 쓸 수 있는 돈", amount: max(0, summary.dailyAllowance ?? 0), strong: true)
                    MoneyRow(title: "이번 주 쓸 수 있는 돈", amount: max(0, summary.weeklyAllowance ?? 0), strong: true)
                } header: { Text("이렇게 계산됩니다") } footer: {
                    Text(preview.income == 0 ? "먼저 수입을 넣어 주세요." : "1주일은 월요일부터 일요일까지입니다. 이미 쓴 돈도 이 안에 들어 있습니다.")
                }
                Section {
                    LabeledAmount(title: "하루 한도", value: $daily)
                    LabeledAmount(title: "1주일 한도", value: $weekly)
                } header: { Text("더 아끼고 싶다면") } footer: {
                    Text("0원이면 제한이 없습니다. 위에서 계산한 금액보다 작게 정했을 때만 한도를 따릅니다.")
                }
            }
            .editorSheet(changed: loaded && [savings, daily, weekly] != saved)
            .navigationTitle("저축과 한도")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        store.update { apply(to: &$0) }
                        if store.problem == nil { dismiss() }
                    }
                }
            }
            .onAppear {
                savings = store.data.settings.savings
                daily = store.data.settings.dailyBudget
                weekly = store.data.settings.weeklyBudget
                loaded = true
            }
        }
    }

    private func apply(to data: inout LedgerData) {
        data.settings.savings = savings
        data.settings.dailyBudget = daily
        data.settings.weeklyBudget = weekly
    }

    /// 저장하기 전에, 넣은 값으로 계산해 보여준다.
    private var preview: BudgetSummary {
        var data = store.data
        apply(to: &data)
        return BudgetEngine(data: data).summary(at: Date())
    }
}

struct CategoryDraft: Identifiable {
    var item: SpendCategory?
    let id = UUID()
}

struct CategoryEditor: View {
    @Environment(LedgerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var item: SpendCategory
    @State private var confirmDelete = false
    private let isNew: Bool
    private let symbols = ["fork.knife", "cup.and.saucer", "bus", "car", "gamecontroller", "film", "cart", "bag", "tshirt",
                           "book", "cross.case", "gift", "airplane", "house", "pawprint", "banknote", "tag", "ellipsis.circle"]

    init(draft: CategoryDraft) {
        isNew = draft.item == nil
        _item = State(initialValue: draft.item ?? SpendCategory(name: ""))
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("이름", text: $item.name)
                Section {
                    TextField("예: 김밥, 학생식당", text: Binding(
                        get: { item.keywords ?? "" }, set: { item.keywords = $0.isEmpty ? nil : $0 }))
                        .accessibilityIdentifier("categoryWords")
                } header: { Text("자동으로 넣을 단어") } footer: {
                    Text("가게 이름에 이 단어가 있으면 이 분류로 넣습니다. 여러 개는 쉼표로 나눕니다.")
                }
                Section("쓸 수 있는 돈") {
                    Picker("정하는 방법", selection: $item.mode) {
                        ForEach(AllocationMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    switch item.mode {
                    case .none: EmptyView()
                    case .percent: AmountField(value: $item.value, unit: "%", limit: 100)
                    case .amount: AmountField(value: $item.value)
                    }
                }
                Section("그림") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 48))]) {
                        ForEach(symbols, id: \.self) { name in
                            Button { item.symbol = name } label: {
                                Image(systemName: name).font(.title3).frame(width: 44, height: 44)
                                    .background(item.symbol == name ? Color.accentColor.opacity(0.2) : .clear,
                                                in: RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(item.symbol == name ? .isSelected : [])
                        }
                    }
                }
                if !isNew {
                    DeleteRow("분류 지우기") { confirmDelete = true }
                        .ask("‘\(item.name)’ 분류를 지울까요?", detail: "이 분류의 거래는 미분류로 남습니다.", isPresented: $confirmDelete) {
                            store.update { $0.removeCategory(item.id) }
                            dismiss()
                        }
                }
            }
            .editorSheet(changed: isNew ? !trimmedName.isEmpty : store.data.categories.first { $0.id == item.id } != item)
            .navigationTitle("분류")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") { save() }.disabled(trimmedName.isEmpty)
                }
            }
            .onChange(of: item.mode) { _, _ in item.value = 0 }
        }
    }

    private var trimmedName: String { item.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        var next = item
        next.name = trimmedName
        store.update { data in
            if let index = data.categories.firstIndex(where: { $0.id == next.id }) {
                data.categories[index] = next
            } else {
                data.categories.append(next)
            }
        }
        if store.problem == nil { dismiss() }
    }
}
