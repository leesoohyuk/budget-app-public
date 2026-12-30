import SwiftUI

extension LedgerData {
    /// 분류마다 정해진 색. 순서대로 돌려 쓴다.
    func color(of category: UUID?) -> Color {
        let colors: [Color] = [.orange, .blue, .purple, .green, .brown, .pink, .red, .indigo, .gray, .teal, .mint, .cyan]
        guard let index = categories.firstIndex(where: { $0.id == category }) else { return .secondary }
        return colors[index % colors.count]
    }
}

/// 종류처럼 한 줄로 보이고, 누르면 목록에서 고르는 분류 칸.
struct CategoryRow: View {
    @Environment(LedgerStore.self) private var store
    @Binding var selection: UUID?

    var body: some View {
        Picker("분류", selection: $selection) {
            ForEach(store.data.categories) { Label($0.name, systemImage: $0.symbol).tag(UUID?.some($0.id)) }
            Label("미분류", systemImage: "questionmark.circle").tag(UUID?.none)
        }
        .accessibilityIdentifier("category")
    }
}

/// 여러 거래의 분류를 바꾸는 창에서 쓰는 단추들.
struct CategoryPicker: View {
    @Environment(LedgerStore.self) private var store
    @Binding var selection: UUID?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
            ForEach(store.data.categories) { chip($0.name, $0.symbol, $0.id) }
            chip("미분류", "questionmark.circle", nil)
        }
        .padding(.vertical, 4)
    }

    private func chip(_ name: String, _ symbol: String, _ id: UUID?) -> some View {
        let chosen = selection == id, color = store.data.color(of: id)
        return Button { selection = id } label: {
            Label(name, systemImage: symbol)
                .font(.subheadline).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 36)
                .padding(.horizontal, 6)
                .foregroundStyle(chosen ? Color.white : .primary)
                .background(chosen ? AnyShapeStyle(id == nil ? Color.gray : color) : AnyShapeStyle(color.opacity(0.15)),
                            in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// 결제, 송금, 입금, 취소 같은 종류를 작은 딱지로 보여준다.
struct TradeBadge: View {
    var trade: EntryType

    var body: some View {
        Text(trade.title).font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .foregroundStyle(color).background(color.opacity(0.14), in: Capsule())
            .fixedSize()
    }

    private var color: Color {
        switch trade.kind {
        case .expense: trade == .payment ? .secondary : .indigo
        case .income: .green
        case .refund: .orange
        case .transfer: .blue
        }
    }
}

/// 갈래별로 묶은 종류 고르기.
struct TradeOptions: View {
    var options: [EntryType]

    var body: some View {
        ForEach(EntryKind.allCases) { kind in
            let list = options.filter { $0.kind == kind }
            if !list.isEmpty {
                Section(kind.title) { ForEach(list) { Label($0.title, systemImage: $0.symbol).tag($0) } }
            }
        }
    }
}
