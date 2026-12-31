import SwiftUI

/// 내역에서 한 가지만 골라 보기.
enum EntryFilter: Hashable {
    case all, type(EntryType), category(UUID?)

    func matches(_ entry: LedgerEntry) -> Bool {
        switch self {
        case .all: true
        case .type(let type): entry.trade == type
        case .category(let id): (entry.kind == .expense || entry.kind == .refund) && entry.categoryID == id
        }
    }
}

struct EntriesView: View {
    @Environment(LedgerStore.self) private var store
    @State private var anchor = Date()
    @State private var search = ""
    @State private var filter = EntryFilter.all
    @State private var adding = false
    @State private var editing: LedgerEntry?
    @State private var selecting = false
    @State private var picked: Set<UUID> = []
    @State private var pickingCategory = false
    @State private var pickingType = false
    @State private var confirmDelete = false
    @State private var message: String?

    var body: some View {
        let engine = store.engine
        let period = engine.period(containing: anchor)
        let shown = shown(in: period)
        NavigationStack {
            List {
                if search.isEmpty { Section { months(period) } }
                if filter != .all { Section { filterRow(shown, engine) } }
                ForEach(grouped(shown), id: \.day) { group in
                    Section(group.day.shortDay) {
                        ForEach(group.entries) { row($0) }
                    }
                }
                if shown.isEmpty {
                    Text(search.isEmpty && filter == .all ? "이 기간에는 거래가 없습니다." : "찾은 거래가 없습니다.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(selecting ? "\(picked.count)개 선택" : "내역")
            .searchable(text: $search, prompt: "가게, 메모 찾기")
            .toolbar { buttons(shown) }
            .safeAreaInset(edge: .bottom) { if selecting { actions } }
            .sheet(isPresented: $adding) { EntryEditor(entry: nil) }
            .sheet(item: $editing) { EntryEditor(entry: $0) }
            .sheet(isPresented: $pickingCategory) {
                BulkCategory(count: picked.count) { apply(.category($0), skipped: "입금과 이동에는 분류가 없어") }
            }
            .sheet(isPresented: $pickingType) { BulkType(count: picked.count) { apply(.type($0)) } }
            .alert("알림", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("확인", role: .cancel) {}
            } message: { Text(message ?? "") }
            // 화면에서 사라진 거래가 골라진 채로 남지 않게 한다.
            .onChange(of: filter) { picked = [] }
            .onChange(of: search) { picked = [] }
            .onChange(of: anchor) { picked = [] }
        }
    }

    // MARK: 목록

    private func months(_ period: Period) -> some View {
        HStack {
            Button("이전 달", systemImage: "chevron.left") { anchor = period.start.addingTimeInterval(-1) }
            Spacer()
            Text("\(period.start.shortDay) – \(period.end.addingTimeInterval(-1).shortDay)")
                .font(.subheadline.weight(.semibold))
            Spacer()
            Button("다음 달", systemImage: "chevron.right") { anchor = period.end }
        }
        .labelStyle(.iconOnly).buttonStyle(.borderless)
    }

    private func filterRow(_ shown: [LedgerEntry], _ engine: BudgetEngine) -> some View {
        // 입금과 이동도 고를 수 있으므로, 부호를 붙이지 않고 취소한 돈만 뺀다.
        let spending = shown.contains { $0.kind == .expense }
        let sum = shown.filter { $0.kind == .transfer || engine.isCounted($0) }
            .reduce(0) { $0 + ($1.kind == .refund && spending ? -$1.amount : $1.amount) }
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(filterName).fontWeight(.semibold)
                Text("\(shown.count)개 · \(won(sum))").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("모두 보기") { filter = .all }.buttonStyle(.borderless)
        }
    }

    private var filterName: String {
        switch filter {
        case .all: "모두"
        case .type(let type): type.title
        case .category(let id): store.data.categories.first { $0.id == id }?.name ?? "미분류"
        }
    }

    private func row(_ entry: LedgerEntry) -> some View {
        Button {
            if selecting { picked.formSymmetricDifference([entry.id]) } else { editing = entry }
        } label: {
            HStack(spacing: 12) {
                if selecting {
                    Image(systemName: picked.contains(entry.id) ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundStyle(picked.contains(entry.id) ? Color.accentColor : .secondary)
                }
                EntryRow(entry: entry)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selecting && picked.contains(entry.id) ? .isSelected : [])
    }

    @ToolbarContentBuilder
    private func buttons(_ shown: [LedgerEntry]) -> some ToolbarContent {
        if selecting {
            let all = Set(shown.map(\.id))
            ToolbarItem(placement: .cancellationAction) {
                Button(picked == all ? "모두 해제" : "모두 선택") { picked = picked == all ? [] : all }
            }
            ToolbarItem(placement: .confirmationAction) { Button("완료") { finish() } }
        } else {
            ToolbarItem(placement: .topBarLeading) {
                Button("선택") { selecting = true }.disabled(shown.isEmpty)
            }
            ToolbarItem(placement: .topBarTrailing) { filterMenu }
            ToolbarItem(placement: .topBarTrailing) { Button("거래 추가", systemImage: "plus") { adding = true } }
        }
    }

    private var filterMenu: some View {
        let used = Set(store.data.entries.map(\.trade))
        return Menu {
            Picker("골라 보기", selection: $filter) {
                Text("모두 보기").tag(EntryFilter.all)
                Section("분류") {
                    ForEach(store.data.categories) { Label($0.name, systemImage: $0.symbol).tag(EntryFilter.category($0.id)) }
                    Label("미분류", systemImage: "questionmark.circle").tag(EntryFilter.category(nil))
                }
                Section("종류") {
                    ForEach(EntryType.allCases.filter(used.contains)) { Label($0.title, systemImage: $0.symbol).tag(EntryFilter.type($0)) }
                }
            }
        } label: {
            Label("골라 보기", systemImage: filter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
    }

    // MARK: 한꺼번에 바꾸기

    private var actions: some View {
        HStack(spacing: 0) {
            Button { pickingCategory = true } label: { action("분류", "tag") }
            Button { pickingType = true } label: { action("종류", "arrow.left.arrow.right") }
            Menu {
                ForEach(store.data.accounts) { account in Button(account.name) { apply(.account(account.id), skipped: "상품권 충전은") } }
                Button("안 정함") { apply(.account(nil), skipped: "상품권 충전은") }
            } label: { action("통장", "creditcard") }
            Menu {
                ForEach(Counting.allCases) { way in Button(way.title) { apply(.counting(way), skipped: "내 통장 이동은 원래 세지 않아") } }
            } label: { action("합계", "sum") }
            Button(role: .destructive) { confirmDelete = true } label: { action("지우기", "trash") }
                .tint(.red)
                .ask("고른 거래 \(picked.count)개를 지울까요?", detail: "되돌릴 수 없습니다.", confirm: "\(picked.count)개 지우기",
                     isPresented: $confirmDelete) {
                    let ids = picked
                    if store.update({ data in data.entries.removeAll { ids.contains($0.id) } }) { finish() }
                }
        }
        .disabled(picked.isEmpty)
        .padding(.vertical, 8).padding(.horizontal, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    private func action(_ title: String, _ symbol: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol).font(.title3).frame(height: 24)
            Text(title).font(.caption2)
        }
        .frame(maxWidth: .infinity).contentShape(Rectangle())
    }

    @discardableResult
    private func apply(_ change: BulkChange, skipped: String = "") -> Bool {
        let ids = picked
        var changed = 0
        guard store.update({ changed = $0.edit(ids, change) }) else { return false }
        finish()
        if changed < ids.count { message = "\(changed)개를 바꿨습니다. \(skipped) \(ids.count - changed)개는 그대로 두었습니다." }
        return true
    }

    private func finish() {
        selecting = false
        picked = []
    }

    // MARK: 고르기

    /// 찾는 중에는 모든 기간에서 찾는다.
    private func shown(in period: Period) -> [LedgerEntry] {
        store.data.entries.filter { entry in
            filter.matches(entry) && (search.isEmpty ? period.contains(entry.date)
                : [entry.merchant, entry.memo, entry.trade.title].contains { $0.localizedCaseInsensitiveContains(search) })
        }
    }

    private func grouped(_ shown: [LedgerEntry]) -> [(day: Date, entries: [LedgerEntry])] {
        Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.date) }
            .map { (day: $0.key, entries: $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.day > $1.day }
    }
}

private struct BulkCategory: View {
    @Environment(\.dismiss) private var dismiss
    @State private var choice: UUID?
    @State private var touched = false
    var count: Int
    /// 저장했으면 true. 저장하지 못하면 고른 것을 그대로 두고 창을 닫지 않는다.
    var done: (UUID?) -> Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    CategoryPicker(selection: Binding(get: { touched ? choice : UUID() }, set: { choice = $0; touched = true }))
                } footer: { Text("고른 거래 \(count)개의 분류를 바꿉니다. 다음부터 같은 가게는 이 분류로 넣습니다.") }
            }
            .editorSheet()
            .navigationTitle("분류 바꾸기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("바꾸기") { if done(choice) { dismiss() } }.disabled(!touched)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// 종류가 많아 메뉴로는 한 화면에 다 안 보여서, 창에 펼쳐 놓는다.
private struct BulkType: View {
    @Environment(\.dismiss) private var dismiss
    @State private var choice: EntryType?
    var count: Int
    var done: (EntryType) -> Bool

    var body: some View {
        NavigationStack {
            Form {
                ForEach(EntryKind.allCases) { kind in
                    Section(kind.title) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                            ForEach(EntryType.pickable.filter { $0.kind == kind }) { button($0) }
                        }
                    }
                }
                Section {} footer: { Text("고른 거래 \(count)개의 종류를 바꿉니다.") }
            }
            .editorSheet()
            .navigationTitle("종류 바꾸기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("바꾸기") { if let choice, done(choice) { dismiss() } }.disabled(choice == nil)
                }
            }
        }
    }

    private func button(_ type: EntryType) -> some View {
        Button { choice = type } label: {
            Label(type.title, systemImage: type.symbol)
                .font(.subheadline).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 36)
                .padding(.horizontal, 6)
                .foregroundStyle(choice == type ? Color.white : .primary)
                .background(choice == type ? Color.accentColor : Color(.systemGray5), in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(choice == type ? .isSelected : [])
    }
}
