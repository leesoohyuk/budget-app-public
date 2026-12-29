import SwiftUI

extension InboxItem {
    var title: String {
        switch reason {
        case .unreadable: "읽지 못한 알림"
        case .duplicate: "같은 결제일 수 있어요"
        case .refund: "원래 결제를 못 찾은 취소"
        case .cardBill: "카드값으로 보여요"
        case .transfer: "내 통장끼리 옮긴 돈일 수 있어요"
        case .plan: "예정된 금액일 수 있어요"
        case .charge: "상품권 충전일 수 있어요"
        case .balance: kind == .expense ? "놓친 상품권 결제가 있어요" : "상품권 잔액이 더 많아요"
        }
    }

    var symbol: String {
        switch reason {
        case .unreadable: "questionmark.circle"
        case .duplicate: "doc.on.doc"
        case .refund: "arrow.uturn.backward.circle"
        case .cardBill: "creditcard"
        case .transfer: "arrow.left.arrow.right"
        case .plan: "calendar"
        case .charge: "plus.circle"
        case .balance: "wallet.bifold"
        }
    }

    var detail: String { [amount.map(won), merchant.isEmpty ? nil : merchant].compactMap { $0 }.joined(separator: " · ") }
}

struct InboxView: View {
    @Environment(LedgerStore.self) private var store
    @State private var opened: InboxItem?
    @State private var pasting = false

    var body: some View {
        NavigationStack {
            List {
                if store.data.inbox.isEmpty {
                    ContentUnavailableView("확인할 알림이 없습니다", systemImage: "checkmark.circle",
                                           description: Text("애매한 결제 알림이 오면 여기에 모입니다."))
                } else {
                    Section {
                        ForEach(store.data.inbox.sorted { $0.date > $1.date }) { item in
                            Button { opened = item } label: { row(item) }.buttonStyle(.plain)
                        }
                    } footer: { Text("확인하기 전에는 합계에 들어가지 않습니다.") }
                }
                Section {
                    Button("알림 글 붙여넣기", systemImage: "doc.on.clipboard") { pasting = true }
                } footer: { Text("자동으로 기록되지 않은 결제 알림의 글을 넣으면 똑같이 처리합니다.") }
            }
            .navigationTitle("확인함")
            .sheet(item: $opened) { InboxDetail(item: $0) }
            .sheet(isPresented: $pasting) { PasteNotice() }
        }
    }

    private func row(_ item: InboxItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: item.symbol).frame(width: 28).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                Text(item.detail.isEmpty ? item.raw : item.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(item.date.shortDay).font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct InboxDetail: View {
    @Environment(LedgerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var remember = true
    @State private var editing = false
    var item: InboxItem

    var body: some View {
        NavigationStack {
            List {
                Section("받은 알림") {
                    Text(item.raw).textSelection(.enabled)
                    Text(item.date, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(.secondary)
                }
                if let related = store.data.entries.first(where: { $0.id == item.relatedID }) {
                    Section("이미 기록한 거래") { EntryRow(entry: related) }
                } else if let plan = (store.data.incomes + store.data.fixed).first(where: { $0.id == item.relatedID }) {
                    Section("예정된 금액") { MoneyRow(title: plan.name, amount: plan.amount) }
                }
                Section {
                    ForEach(Array(store.data.choices(for: item).enumerated()), id: \.offset) { _, choice in
                        Button(title(choice), role: choice == .drop ? .destructive : nil) { choose(choice) }
                    }
                    if item.reason != .balance { Button("직접 고쳐서 기록") { editing = true } }
                } footer: { Text(help) }
                if store.data.canRemember(item) {
                    Section {
                        Toggle("다음부터 자동으로 제외", isOn: $remember)
                    } footer: { Text("‘카드값이에요’를 누르면 이 통장에서 나가는 ‘\(item.merchant)’ 출금을 제외하는 규칙이 생깁니다. 설정의 예외 규칙에서 지울 수 있습니다.") }
                }
            }
            .navigationTitle(heading)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
            .sheet(isPresented: $editing, onDismiss: {
                if !store.data.inbox.contains(where: { $0.id == item.id }) { dismiss() }
            }) { EntryEditor(entry: store.data.draft(for: item), inboxID: item.id) }
        }
    }

    private var heading: String { store.data.isChargeCancel(item) ? "원래 충전을 못 찾은 취소" : item.title }

    private func title(_ choice: InboxChoice) -> String {
        switch choice {
        case .record:
            switch item.reason {
            case .duplicate: "따로 결제했어요"
            case .refund: store.data.isChargeCancel(item) ? "충전 취소로 기록할게요" : "환불로 기록할게요"
            case .balance: "차이를 쓴 돈으로 기록"
            default: item.kind == .income ? "수입이에요" : item.kind == .refund ? "환불이에요" : "지출이에요"
            }
        case .same: "같은 결제예요"
        case .transfer: "내 통장끼리 옮겼어요"
        case .cardBill: "카드값이에요"
        case .plan: "예정된 금액이 맞아요"
        case .charge(let id): (store.data.account(id)?.name ?? "상품권") + " 충전이에요"
        case .bonus: "적립·환급받았어요"
        case .drop: "기록하지 않기"
        }
    }

    private var help: String {
        switch item.reason {
        case .unreadable: "금액이나 종류를 확실히 읽지 못했습니다."
        case .duplicate: "두 앱이 같은 결제를 알렸으면 ‘같은 결제예요’를 누르세요. 거래는 하나만 남습니다."
        case .refund: store.data.isChargeCancel(item) ? "상품권 잔액에서 이만큼 뺍니다. 쓴 돈은 바뀌지 않습니다."
            : "환불로 기록하면 이번 달 쓴 돈에서 뺍니다."
        case .cardBill: "카드로 결제할 때 이미 지출로 셌다면, 카드값은 합계에서 빼야 두 번 세지 않습니다."
        case .transfer: "내 통장끼리 옮긴 돈은 지출이나 수입으로 세지 않습니다."
        case .plan: "맞으면 예정된 금액 대신 실제 금액으로 계산합니다."
        case .charge: "충전은 지출로 세지 않고, 상품권을 쓸 때 셉니다."
        case .balance: "알림에 적힌 잔액과 가계부의 계산이 이만큼 다릅니다."
        }
    }

    private func choose(_ choice: InboxChoice) {
        if store.update({ $0.resolve(item.id, as: choice, remember: remember) }) { dismiss() }
    }
}

struct PasteNotice: View {
    @Environment(LedgerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var account = ""
    @State private var result: AutoResult?

    var body: some View {
        NavigationStack {
            Form {
                Section("알림 글") {
                    TextField("알림 글을 붙여넣으세요", text: $text, axis: .vertical)
                        .lineLimit(4...10).accessibilityIdentifier("notice")
                }
                Picker("카드·통장", selection: $account) {
                    Text("알림 글에서 찾기").tag("")
                    ForEach(store.data.accounts) { Text($0.name).tag($0.name) }
                }
            }
            .navigationTitle("알림 글 붙여넣기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("기록") { record() }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("recordNotice")
                }
            }
            .alert(result.map { [$0.title, $0.amount.map(won)].compactMap { $0 }.joined(separator: " ") } ?? "",
                   isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } }), presenting: result) { result in
                Button("확인") { if result.status != .ignored { dismiss() } }
            } message: { Text($0.note) }
        }
    }

    private func record() {
        var made: AutoResult?
        if store.update({ made = $0.receive(String(text.prefix(PaymentParser.maxLength)), account: account.isEmpty ? nil : account) }) { result = made }
    }
}
