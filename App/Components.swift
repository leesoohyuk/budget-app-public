import SwiftUI

/// 쉼표를 넣어 보여주는 금액 입력칸. 글자를 칠 때마다 값이 바로 반영된다.
struct AmountField: View {
    @Binding var value: Int
    /// 화면 테스트에서 찾는 이름.
    var id = ""
    /// 화면 읽기 기능이 읽어 주는 이름.
    var label = "금액"
    var unit = "원"
    var limit = LedgerData.maxAmount
    /// 화면이 열리면 바로 입력할 수 있게 한다.
    var autofocus = false

    var body: some View {
        HStack {
            NumberField(value: $value, id: id, label: label, limit: limit, autofocus: autofocus)
            Text(unit).foregroundStyle(.secondary)
        }
    }
}

/// SwiftUI 입력칸은 글자를 받은 뒤에 쉼표를 넣어서, 빨리 치면 그 사이의 숫자가 사라진다.
/// UIKit 입력칸은 글자가 들어오기 직전에 고칠 수 있어 숫자를 잃지 않는다.
private struct NumberField: UIViewRepresentable {
    @Binding var value: Int
    var id: String
    var label: String
    var limit: Int
    var autofocus: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.placeholder = "0"
        field.keyboardType = .numberPad
        field.textAlignment = .right
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.delegate = context.coordinator
        field.accessibilityIdentifier = id
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if autofocus { Task { @MainActor in field.becomeFirstResponder() } }
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        field.accessibilityLabel = label
        if AmountText.parse(field.text ?? "", limit: limit) != value { field.text = AmountText.format(value) }
    }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: NumberField
        init(_ parent: NumberField) { self.parent = parent }

        func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange,
                       replacementString string: String) -> Bool {
            let (text, cursor) = AmountText.edit(field.text ?? "", range, string, limit: parent.limit)
            field.text = text
            if let place = field.position(from: field.beginningOfDocument, offset: cursor) {
                field.selectedTextRange = field.textRange(from: place, to: place)
            }
            parent.value = AmountText.parse(text, limit: parent.limit)
            return false
        }
    }
}

enum AmountText {
    static func parse(_ text: String, limit: Int) -> Int {
        min(Int(text.filter { "0123456789".contains($0) }.prefix(12)) ?? 0, limit)
    }

    static func format(_ value: Int) -> String {
        value == 0 ? "" : value.formatted(.number.locale(Locale(identifier: "ko_KR")))
    }

    /// 글자를 바꾼 뒤 쉼표를 다시 넣고, 커서는 뒤에 남은 숫자 개수를 기준으로 맞춘다.
    static func edit(_ old: String, _ range: NSRange, _ typed: String, limit: Int) -> (text: String, cursor: Int) {
        let text = old as NSString
        var range = range, typed = typed
        // 붙여 넣은 글에서는 처음 나오는 숫자만 쓴다. "5,500.50"이 550,050원이 되면 안 된다.
        if typed.count > 1 {
            typed = typed.range(of: "[0-9][0-9,]*", options: .regularExpression).map { String(typed[$0]) } ?? ""
            if typed.isEmpty, range.length == 0 { return (old, range.location) }
        }
        // 쉼표만 지우면 아무 일도 없는 것처럼 보이므로 앞 숫자를 지운다.
        if typed.isEmpty, range.location > 0, text.substring(with: range) == "," {
            range = NSRange(location: range.location - 1, length: 2)
        }
        let after = text.substring(from: range.location + range.length).filter(\.isNumber).count
        let result = format(parse(text.replacingCharacters(in: range, with: typed), limit: limit))
        var cursor = result.count, passed = 0
        for character in result.reversed() where passed < after {
            cursor -= 1
            if character.isNumber { passed += 1 }
        }
        return (result, cursor)
    }
}

struct LabeledAmount: View {
    var title: String
    @Binding var value: Int
    var body: some View {
        HStack {
            Text(title)
            AmountField(value: $value, label: title)
        }
    }
}

struct MoneyRow: View {
    var title: String
    var amount: Int
    var strong = false
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(won(amount)).monospacedDigit()
        }
        .fontWeight(strong ? .semibold : .regular)
        .accessibilityElement(children: .combine)
    }
}

struct EntryRow: View {
    @Environment(LedgerStore.self) private var store
    var entry: LedgerEntry

    var body: some View {
        let category = store.data.categories.first { $0.id == entry.categoryID }
        let counted = store.engine.isCounted(entry)
        let color = entry.kind == .expense || entry.kind == .refund ? store.data.color(of: entry.categoryID) : .secondary
        HStack(spacing: 12) {
            Image(systemName: symbol(category)).font(.subheadline).foregroundStyle(color)
                .frame(width: 34, height: 34).background(color.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.merchant.isEmpty ? entry.trade.title : entry.merchant).lineLimit(1)
                HStack(spacing: 5) {
                    TradeBadge(trade: entry.trade)
                    Text(detail(category)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(signed).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(entry.kind.isIncoming && counted ? Color.green : .primary)
                if !counted && entry.kind != .transfer {
                    Text("합계 제외").font(.caption).foregroundStyle(.secondary)
                }
            }
            .opacity(counted ? 1 : 0.55)
        }
        // 이게 없으면 글자가 있는 곳만 눌리고, 가게 이름과 금액 사이의 빈 곳은 눌리지 않는다.
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var signed: String {
        switch entry.kind {
        case .expense: "-" + won(entry.amount)
        case .income, .refund: "+" + won(entry.amount)
        case .transfer: won(entry.amount)
        }
    }

    private func symbol(_ category: SpendCategory?) -> String {
        guard entry.kind == .expense || entry.kind == .refund else { return entry.trade.symbol }
        return entry.planID != nil ? "calendar" : category?.symbol ?? "questionmark.circle"
    }

    private func detail(_ category: SpendCategory?) -> String {
        let account = store.data.accounts.first { $0.id == entry.accountID }?.name
        let plan = (store.data.fixed + store.data.incomes).first { $0.id == entry.planID }?.name
        let spending = entry.kind == .expense || entry.kind == .refund
        return [plan ?? (spending ? category?.name ?? "미분류" : nil), account, entry.face.map { "상품권 " + won($0) },
                entry.isAuto == true ? "자동" : nil].compactMap { $0 }.joined(separator: " · ")
    }
}

/// 저장하지 못한 이유를 알린다. 입력창이 열려 있으면 그 창 위에 띄운다.
/// 뒤 화면에서 띄우면 입력창이 닫혀 쓰던 내용이 사라진다.
struct ProblemAlert: ViewModifier {
    @Environment(LedgerStore.self) private var store
    /// 입력창이면 그 창의 이름표.
    var sheet: UUID?

    func body(content: Content) -> some View {
        content.alert("확인해 주세요", isPresented: Binding(
            get: { store.problem != nil && store.openSheets.last == sheet }, set: { if !$0 { store.problem = nil } })) {
            Button("확인", role: .cancel) {}
        } message: { Text(store.problem ?? "") }
    }
}

private struct EditorSheet: ViewModifier {
    @Environment(LedgerStore.self) private var store
    @State private var id = UUID()
    var changed: Bool

    func body(content: Content) -> some View {
        content
            .interactiveDismissDisabled(changed)
            .modifier(ProblemAlert(sheet: id))
            .onAppear { if !store.openSheets.contains(id) { store.openSheets.append(id) } }
            .onDisappear { store.openSheets.removeAll { $0 == id } }
    }
}

extension View {
    /// 고친 내용이 있으면 아래로 밀어도 닫히지 않는다. 그만두려면 취소를 누른다.
    func editorSheet(changed: Bool = false) -> some View { modifier(EditorSheet(changed: changed)) }
}

extension Date {
    var shortDay: String {
        formatted(.dateTime.month().day().weekday(.abbreviated).locale(Locale(identifier: "ko_KR")))
    }
}
