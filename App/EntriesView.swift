import SwiftUI

struct EntriesView: View {
    @Environment(LedgerStore.self) private var store
    @State private var anchor = Date()
    @State private var search = ""
    @State private var adding = false
    @State private var editing: LedgerEntry?

    var body: some View {
        let engine = store.engine
        let period = engine.period(containing: anchor)
        let days = grouped(period)
        NavigationStack {
            List {
                if search.isEmpty {
                    Section {
                        HStack {
                            Button("이전 달", systemImage: "chevron.left") {
                                anchor = period.start.addingTimeInterval(-1)
                            }
                            Spacer()
                            Text("\(period.start.shortDay) – \(period.end.addingTimeInterval(-1).shortDay)")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Button("다음 달", systemImage: "chevron.right") { anchor = period.end }
                        }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                }
                ForEach(days, id: \.day) { group in
                    Section(group.day.shortDay) {
                        ForEach(group.entries) { entry in
                            Button { editing = entry } label: { EntryRow(entry: entry) }.buttonStyle(.plain)
                        }
                    }
                }
                if days.isEmpty {
                    Text(search.isEmpty ? "이 기간에는 거래가 없습니다." : "찾은 거래가 없습니다.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("내역")
            .searchable(text: $search, prompt: "가게, 메모 찾기")
            .toolbar { Button("거래 추가", systemImage: "plus") { adding = true } }
            .sheet(isPresented: $adding) { EntryEditor(entry: nil) }
            .sheet(item: $editing) { EntryEditor(entry: $0) }
        }
    }

    /// 찾는 중에는 모든 기간에서 찾는다.
    private func grouped(_ period: Period) -> [(day: Date, entries: [LedgerEntry])] {
        let shown = store.data.entries.filter { entry in
            search.isEmpty ? period.contains(entry.date)
                : [entry.merchant, entry.memo].contains { $0.localizedCaseInsensitiveContains(search) }
        }
        return Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.date) }
            .map { (day: $0.key, entries: $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.day > $1.day }
    }
}
