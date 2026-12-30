import SwiftUI

struct EntryEditor: View {
    @Environment(LedgerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: LedgerEntry
    @State private var pickedCategory: Bool
    @State private var confirmDelete = false
    private let isNew: Bool
    private let opened: LedgerEntry
    private let original: LedgerEntry?
    /// 확인함에서 열었으면 저장할 때 그 항목을 지운다.
    private let inboxID: UUID?

    init(entry: LedgerEntry?, inboxID: UUID? = nil) {
        isNew = entry == nil || inboxID != nil
        self.inboxID = inboxID
        original = inboxID == nil ? entry : nil
        var entry = entry
        // 상품권 결제는 가게에서 낸 금액을 보여 주고, 저장할 때 실제 부담으로 바꾼다.
        if let shown = entry, !shown.isCharge, !shown.isChargeCancel {
            entry?.amount = shown.faceValue
            entry?.face = nil
        }
        _pickedCategory = State(initialValue: entry?.categoryID != nil)
        opened = entry ?? LedgerEntry(date: Date(), kind: .expense, amount: 0, merchant: "")
        _draft = State(initialValue: opened)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("종류", selection: Binding(get: { draft.trade }, set: { choose($0) })) { TradeOptions(options: trades) }
                    if draft.kind == .expense || draft.kind == .refund {
                        CategoryRow(selection: Binding(
                            get: { draft.categoryID },
                            set: { draft.categoryID = $0; draft.picked = true; pickedCategory = true }))
                    }
                    HStack {
                        Text(voucher != nil ? "상품권 금액" : draft.isCharge ? "낸 돈" : draft.isChargeCancel ? "돌려받은 돈" : "금액")
                        AmountField(value: $draft.amount, id: "amount", autofocus: draft.amount == 0)
                    }
                    if let voucher {
                        MoneyRow(title: "지출로 셀 금액", amount: cost(voucher))
                    }
                    TextField(draft.kind == .income ? "보낸 사람이나 내용" : "가게나 내용", text: $draft.merchant)
                        .accessibilityIdentifier("merchant")
                    DatePicker("날짜", selection: $draft.date)
                }
                Section {
                    Picker("카드·통장", selection: $draft.accountID) {
                        Text("안 정함").tag(UUID?.none)
                        ForEach(store.data.accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    if draft.isCharge {
                        Picker("충전한 상품권", selection: $draft.chargeTo) {
                            ForEach(store.data.accounts.filter(\.isPrepaid)) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                        if let account = store.data.prepaid(draft.chargeTo) {
                            LabeledAmount(title: "충전된 금액", value: Binding(
                                get: { draft.face ?? account.face(for: draft.amount) }, set: { draft.face = $0 }))
                        }
                    }
                    // 고정 지출은 알림이 오면 저절로 연결된다. 이미 연결된 것만 보여주고 끊을 수 있게 한다.
                    if draft.kind == .income, !plans.isEmpty {
                        Picker("예정된 수입", selection: $draft.planID) {
                            Text("해당 없음").tag(UUID?.none)
                            ForEach(plans) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                    } else if let plan = store.data.fixed.first(where: { $0.id == draft.planID }) {
                        LabeledContent("고정 지출", value: plan.name)
                        Button("고정 지출 연결 끊기") { draft.planID = nil }
                    }
                } footer: {
                    if draft.planID != nil {
                        Text("예정된 금액 대신 이 거래의 금액으로 계산합니다.")
                    } else if draft.trade == .cash {
                        Text("인출한 돈을 쓴 돈으로 셉니다. 현금으로 산 것을 하나씩 따로 적는다면 종류를 ‘내 통장 이동’으로 바꾸세요.")
                    } else if draft.trade == .cardBill {
                        Text("카드로 결제할 때 이미 셌으므로 카드값은 합계에서 빠집니다.")
                    }
                }
                Section {
                    if draft.kind != .transfer {
                        Picker("합계", selection: $draft.counting) {
                            ForEach(Counting.allCases) { Text($0.title).tag($0) }
                        }
                    }
                    TextField("메모", text: $draft.memo, axis: .vertical)
                } footer: {
                    if draft.kind != .transfer, draft.counting == .auto, draft.trade != .cardBill, store.engine.rule(for: draft) != nil {
                        Text("예외 규칙에 따라 이 거래는 합계에서 빠집니다.")
                    }
                }
                if !isNew {
                    DeleteRow("거래 지우기") { confirmDelete = true }
                        .ask("이 거래를 지울까요?", isPresented: $confirmDelete) {
                            store.update { data in data.entries.removeAll { $0.id == draft.id } }
                            dismiss()
                        }
                }
            }
            .editorSheet(changed: edited)
            .navigationTitle(isNew ? "거래 추가" : "거래 고치기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") { save() }.disabled(draft.amount == 0 && !(draft.isCharge && draft.face != nil)).accessibilityIdentifier("save")
                }
            }
            .onChange(of: draft.merchant) { _, name in
                // 직접 고르지 않았다면 같은 가게의 지난 분류를 따라간다.
                if !pickedCategory, draft.kind == .expense || draft.kind == .refund {
                    draft.categoryID = store.data.suggestedCategory(for: name)
                }
            }
        }
    }

    /// 화면을 다시 그리면 새 거래의 처음 값이 새로 만들어지므로 id와 날짜는 비교하지 않는다.
    private var edited: Bool {
        guard isNew, inboxID == nil else { return draft != opened }
        return draft.amount != 0 || !draft.merchant.isEmpty || !draft.memo.isEmpty || pickedCategory || draft.trade != opened.trade
    }

    /// 충전은 상품권이 있을 때만, 충전 취소는 이미 그런 거래일 때만 보인다.
    private var trades: [EntryType] {
        EntryType.allCases.filter {
            $0 == .chargeCancel ? draft.trade == .chargeCancel
                : $0 != .charge || draft.isCharge || store.data.accounts.contains(where: \.isPrepaid)
        }
    }

    private func choose(_ trade: EntryType) {
        draft.setTrade(trade)
        if trade == .charge, draft.chargeTo == nil { draft.chargeTo = store.data.accounts.first(where: \.isPrepaid)?.id }
        if !pickedCategory, trade.kind == .expense || trade.kind == .refund {
            draft.categoryID = store.data.suggestedCategory(for: draft.merchant)
        }
    }

    private var voucher: Account? {
        draft.kind == .expense || draft.kind == .refund ? store.data.prepaid(draft.accountID) : nil
    }

    /// 금액과 상품권을 바꾸지 않았으면 기록할 때 계산한 부담을 그대로 둔다.
    private func cost(_ account: Account) -> Int {
        if let original, original.accountID == account.id, original.face == draft.amount { return original.amount }
        var data = store.data
        data.entries.removeAll { $0.id == draft.id }
        return data.voucherCost(draft.amount, from: account)
    }

    /// 고른 날짜가 든 달에 해당하는 예정만 보여준다.
    private var plans: [PlanItem] {
        guard draft.kind != .transfer else { return [] }
        let engine = store.engine
        let period = engine.period(containing: draft.date)
        return (draft.kind == .income ? store.data.incomes : store.data.fixed)
            .filter { engine.occurrence(of: $0, in: period) != nil }
    }

    private func save() {
        var entry = draft
        entry.merchant = entry.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        if entry.kind != .transfer { entry.chargeTo = nil }
        if let voucher {
            entry.face = draft.amount
            entry.amount = cost(voucher)
        } else if let account = store.data.prepaid(entry.chargeTo) {
            entry.face = entry.face ?? account.face(for: entry.amount)
        } else if !(entry.isChargeCancel && store.data.prepaid(entry.accountID) != nil) {
            entry.face = nil
        }
        if entry.kind == .income || entry.kind == .transfer { entry.categoryID = nil }
        if !plans.contains(where: { $0.id == entry.planID }) { entry.planID = nil }
        store.update { data in
            if let index = data.entries.firstIndex(where: { $0.id == entry.id }) {
                data.entries[index] = entry
            } else {
                data.entries.append(entry)
            }
            data.inbox.removeAll { $0.id == inboxID }
        }
        if store.problem == nil { dismiss() }
    }
}
