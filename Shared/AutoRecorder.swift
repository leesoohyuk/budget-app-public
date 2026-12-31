import Foundation

/// 자동으로 기록하기 애매해서 사람이 골라야 하는 알림.
struct InboxItem: Codable, Equatable, Identifiable {
    enum Reason: String, Codable {
        case unreadable, duplicate, refund, cardBill, transfer, plan
        /// 상품권 충전으로 보임.
        case charge
        /// 한 앱에 통장이 여럿인데 어느 것인지 모름.
        case account
        /// 알림에 적힌 상품권 잔액이 계산과 다름.
        case balance
    }

    var id = UUID()
    var date: Date
    var raw: String
    var reason: Reason
    var amount: Int?
    var kind = EntryKind.expense
    var merchant = ""
    var accountID: UUID?
    /// 같은 결제로 보이는 거래, 또는 예정된 수입·고정 지출.
    var relatedID: UUID?
    var type: EntryType?
    /// 어느 통장인지 모를 때 고를 수 있는 것들.
    var candidates: [UUID]?
    var app: String?
}

enum InboxChoice: Equatable {
    /// 새 거래로 기록.
    case record
    /// 이미 있는 거래와 같아서 기록하지 않음.
    case same
    case transfer
    case cardBill
    case plan
    /// 이 상품권을 충전함.
    case charge(UUID)
    /// 상품권 적립·환급.
    case bonus
    /// 이 카드·통장의 거래.
    case from(UUID)
    case drop
}

struct AutoResult: Equatable {
    enum Status: Equatable { case recorded, needsCheck, ignored }
    /// 동전이 나가는지, 들어오는지.
    enum Flow: Equatable { case out, into, none }
    var status: Status
    var title: String
    var amount: Int?
    var flow = Flow.none
    /// 받은 알림 목록에 남기는 설명.
    var note: String
}

extension Account {
    func isLinked(_ app: String) -> Bool { apps?.contains(app) == true }
}

extension LedgerData {
    private static let nearby: TimeInterval = 10 * 60

    // MARK: 알림을 보낸 앱

    /// 앱을 카드·통장 하나에 잇는다. nil 이면 이은 것을 끊고 다시 물어본다.
    mutating func link(app: String, to id: UUID?) {
        for i in accounts.indices {
            accounts[i].apps?.removeAll { $0 == app }
            if accounts[i].apps?.isEmpty == true { accounts[i].apps = nil }
        }
        newApps.removeAll { $0 == app }
        if let index = accounts.firstIndex(where: { $0.id == id }) {
            accounts[index].apps = (accounts[index].apps ?? []) + [app]
        } else { newApps.append(app) }
    }

    /// 한 앱에 통장이 여럿이면 모두 이어 둔다. 이미 이어져 있으면 끊는다.
    mutating func toggle(app: String, _ id: UUID) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        if accounts[index].isLinked(app) {
            accounts[index].apps?.removeAll { $0 == app }
            if accounts[index].apps?.isEmpty == true { accounts[index].apps = nil }
        } else { accounts[index].apps = (accounts[index].apps ?? []) + [app] }
        newApps.removeAll { $0 == app }
        if !accounts.contains(where: { $0.isLinked(app) }) { newApps.append(app) }
    }

    /// 어느 앱의 알림인지 알면 이어 둔 카드·통장으로 기록하고, 처음 보는 앱이면 나중에 고르도록 적어 둔다.
    mutating func receive(_ raw: String, account name: String? = nil, app: String?, at now: Date = Date()) -> AutoResult {
        let app = String((app ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        let linked = app.isEmpty ? [] : accounts.filter { $0.isLinked(app) }
        // 한 앱에 카드·통장이 여럿이면 알림에 적힌 이름이나 끝번호로 고르고, 그래도 모르면 짐작하지 않고 묻는다.
        var found = linked.first, candidates: [UUID] = []
        if linked.count > 1 || linked.first?.role == nil, !linked.isEmpty {
            switch subject(of: raw, linked: linked) {
            case .one(let account): found = account
            case .none where linked.count == 1: break
            case .none: candidates = linked.map(\.id)
            case .unclear:
                candidates = linked.count > 1 ? linked.map(\.id) : accounts.filter { $0.role != .wallet }.map(\.id)
            }
        }
        let result = receive(raw, account: candidates.isEmpty ? found?.name ?? name : nil, candidates: candidates, from: app, at: now)
        if !app.isEmpty, linked.isEmpty, result.status != .ignored, !newApps.contains(app), newApps.count < 30 { newApps.append(app) }
        return result
    }

    // MARK: 알림 한 개 처리

    /// 확실하면 거래로 기록하고, 애매하면 확인함에 넣는다.
    mutating func receive(_ raw: String, account name: String? = nil, candidates: [UUID] = [], from app: String = "",
                          at now: Date = Date(),
                          calendar: Calendar? = nil) -> AutoResult {
        // 결제 알림은 짧다. 비정상적으로 긴 글이 앱을 멈추게 하지 않도록 자른다.
        let raw = String(raw.prefix(PaymentParser.maxLength))
        let unsure = !candidates.isEmpty
        // 단축어를 직접 실행하면 알림이 없어 내용이 비어 있다. 확인함에 빈 항목을 남기지 않는다.
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return AutoResult(status: .ignored, title: "연결 확인", amount: nil, note: "연결됐습니다. 결제 알림이 오면 저절로 기록합니다.")
        }
        var engine = BudgetEngine(data: self)
        if let calendar { engine.calendar = calendar }
        var source = unsure ? nil : findAccount(named: name, in: raw)
        var parsed = PaymentParser.parse(
            raw, accountNames: accounts.flatMap(\.aliases), fromWallet: account(source)?.role == .wallet)
        guard parsed.kind != .ignored else {
            return AutoResult(status: .ignored, title: parsed.kind.rawValue, amount: parsed.amount, note: "결제가 아닌 알림이라 기록 안 함")
        }

        // 통장 이름 없이 "상품권 90,000원 출금"만 있으면 상품권을 쓴 것이 아니라 충전한 것이다.
        if parsed.isBankMove, prepaid(source) != nil, findAccount(named: name, in: "") == nil { source = nil }
        let voucher = prepaid(source)
        // 돌려받은 돈이 함께 적혀 있으면 큰 쪽이 취소한 충전 금액이다.
        if voucher != nil, parsed.isChargeCancel, let face = parsed.amounts.max() {
            parsed.amount = face
            parsed.kind = .cancel
        }
        let kind: EntryKind = switch parsed.kind {
        case .income: .income
        case .cancel: .refund
        default: .expense
        }
        var entry = LedgerEntry(
            date: now, kind: kind, amount: parsed.amount ?? 0, merchant: parsed.merchant,
            accountID: source, isAuto: true, bankMove: parsed.isBankMove ? true : nil, type: parsed.type,
            apps: app.isEmpty ? nil : [app])

        func ask(_ reason: InboxItem.Reason, _ related: UUID? = nil, _ note: String) -> AutoResult {
            inbox.append(InboxItem(
                date: now, raw: parsed.amount == nil ? PaymentParser.maskedCodes(raw) : raw, reason: reason, amount: parsed.amount, kind: kind, merchant: parsed.merchant,
                accountID: source, relatedID: related, type: parsed.type,
                candidates: reason == .account ? candidates : nil, app: app.isEmpty ? nil : app))
            return AutoResult(status: .needsCheck, title: "확인 필요", amount: parsed.amount, note: "확인함: " + note)
        }
        // 놓친 결제나 충전이 있으면 상품권 알림에 적힌 잔액이 계산과 달라진다.
        let known = voucher.map { id in entries.contains { $0.face != nil && ($0.accountID == id.id || $0.chargeTo == id.id) } }
        defer {
            if let voucher, let shown = parsed.balance {
                checkBalance(of: voucher, shown: shown, known: known == true, raw: raw, at: now)
            }
        }
        func keep(_ title: String, _ flow: AutoResult.Flow, _ note: String) -> AutoResult {
            entries.append(entry)
            return AutoResult(status: .recorded, title: title, amount: entry.amount, flow: flow, note: note)
        }

        // 상품권 앱의 충전 알림. 실제로 낸 돈은 통장 출금 알림과 짝지어 맞춘다.
        if let voucher, parsed.isCharge, !raw.contains("취소"), !raw.contains("환불"), let face = parsed.amounts.max() {
            parsed.amount = face
            if parsed.isUnsureCharge { return ask(.charge, nil, "상품권 충전인지 상품권으로 쓴 것인지 모름") }
            // 같은 충전 알림이 두 번 올 수도, 정말 두 번 충전했을 수도 있다.
            if let same = entries.last(where: {
                $0.chargeTo == voucher.id && $0.face == face && $0.accountID == nil && $0.isAuto == true
                    && abs($0.date.timeIntervalSince(now)) <= Self.nearby
            }) { return ask(.duplicate, same.id, "조금 전 충전과 같은 충전일 수 있음") }
            return charge(voucher, face: face, amounts: parsed.amounts, at: now)
        }

        // 충전 취소는 원래 충전을 찾아 그만큼 상품권 잔액에서 뺀다.
        if let voucher, parsed.isChargeCancel, let face = parsed.amount {
            guard let original = originalCharge(of: voucher, face: face, at: now) else {
                return ask(.refund, nil, "취소한 충전을 찾지 못함")
            }
            entry = chargeCancelEntry(voucher, paid: original.amount, face: face, at: now)
            entry.refundOf = original.id
            // 통장 입금 알림이 먼저 와서 수입으로 기록했으면 바로잡는다.
            if let index = entries.lastIndex(where: {
                $0.kind == .income && $0.isAuto == true && $0.planID == nil && $0.amount == original.amount
                    && abs($0.date.timeIntervalSince(now)) <= Self.nearby
            }) {
                entries[index].kind = .transfer
                entries[index].categoryID = nil
                entry.bankMove = true
            }
            return keep(entry.merchant, .none, "충전 취소로 상품권 잔액에서 \(won(face)) 뺌")
        }

        // 통장에서 충전한 돈이 나갔다는 알림.
        let named = voucher == nil ? vouchers(in: raw) : []
        let leaving = parsed.amounts.count == 1 && (parsed.isBankMove || (parsed.isCharge && parsed.looksLikeTransfer))
        if voucher == nil, !unsure, leaving, !parsed.isIncoming, let paid = parsed.amount {
            // 상품권 앱 알림이 먼저 왔으면 실제 출금액과 통장을 채운다.
            if let index = entries.lastIndex(where: {
                $0.isCharge && $0.isAuto == true && $0.accountID == nil
                    && abs($0.date.timeIntervalSince(now)) <= Self.nearby
                    && ($0.amount == paid || (named.map(\.id).contains($0.chargeTo!) && Self.plausible(paid, for: $0.face ?? 0)))
            }) {
                entries[index].amount = paid
                entries[index].accountID = source
                return AutoResult(status: .recorded, title: entries[index].merchant, amount: paid, note: "상품권 충전 알림과 짝지음")
            }
            if named.count == 1 {
                entry = chargeEntry(named[0], paid: paid, face: named[0].face(for: paid), from: source, at: now)
                return keep(entry.merchant, .none, "상품권 충전으로 기록. 충전 금액은 할인 \(named[0].discount ?? 0)%로 계산함")
            }
            if named.count > 1 {
                entry.kind = .expense
                return ask(.charge, nil, "어느 상품권을 충전했는지 모름")
            }
        }

        // 매달 내 다른 통장에 넣는 돈처럼 고정 지출 이름과 금액이 맞으면, 내 돈끼리 옮긴 것이거나 어디서 나갔는지 몰라도 된다.
        if unsure || parsed.looksLikeTransfer, parsed.isBankMove || parsed.looksLikeTransfer,
           kind == .expense, !parsed.isIncoming, !raw.contains("취소"), parsed.amount != nil,
           let plan = engine.summary(at: now).fixed.first(where: {
               ($0.actual ?? 0) == 0 && $0.item.amount == entry.amount && Self.mentions($0.item.name, in: raw)
                   && account(source)?.name != $0.item.name
           }) {
            entry.planID = plan.id
            entry.accountID = source ?? plan.item.accountID
            entry.bankMove = true
            entry.type = entry.type ?? .sent
            return keep(plan.item.name, .out, "‘\(plan.item.name)’와 짝지음")
        }
        if unsure, let amount = parsed.amount ?? parsed.amounts.max() {
            parsed.amount = amount
            return ask(.account, nil, "이 앱의 어느 카드·통장인지 모름")
        }

        guard parsed.kind != .unknown, parsed.amount != nil else {
            return parsed.looksLikeTransfer
                ? ask(.transfer, nil, "내 돈끼리 옮긴 것일 수 있음") : ask(.unreadable, nil, "금액이나 종류가 확실하지 않음")
        }

        // 상품권은 할인받은 만큼 실제 부담이 적다.
        if kind == .expense { entry = priced(entry) }

        // 은행 앱과 모아 보는 앱이 같은 거래를 알렸다. 같은 앱이 또 알린 것이면 정말 두 번일 수 있어 아래에서 묻는다.
        if !app.isEmpty, source != nil, !entry.merchant.isEmpty, let index = entries.lastIndex(where: {
            $0.kind == kind && $0.isAuto == true && $0.accountID == source && $0.faceValue == entry.faceValue
                && $0.apps?.isEmpty == false && $0.apps?.contains(app) == false
                && Self.sameName($0.merchant, entry.merchant) && abs($0.date.timeIntervalSince(now)) <= Self.nearby
        }) {
            entries[index].apps?.append(app)
            return AutoResult(status: .recorded, title: entries[index].merchant, amount: entries[index].amount,
                              note: "같은 거래를 두 앱이 알려서 하나로 합침")
        }

        // 같은 취소를 두 번 알리면 두 번 되돌리지 않는다.
        if kind == .refund, let same = entries.last(where: {
            $0.kind == .refund && $0.isAuto == true && $0.faceValue == entry.amount && !entry.merchant.isEmpty
                && Self.sameName($0.merchant, entry.merchant) && abs($0.date.timeIntervalSince(now)) <= Self.nearby
        }) {
            // 상품권 결제의 취소는 상품권 거래로 적으므로, 다른 앱이 알린 것이면 원래 두 번 오는 조합이다.
            let shared = same.counting == .exclude && same.accountID != source
            guard shared || layer(same.accountID) != layer(source) else {
                return ask(.duplicate, same.id, "조금 전 취소와 같은 취소일 수 있음")
            }
            return AutoResult(status: .recorded, title: same.merchant, amount: same.amount, note: "같은 취소를 두 앱이 알려서 하나로 합침")
        }

        // 1. 취소·환불은 원래 결제를 찾아 그대로 되돌린다.
        if kind == .refund, let original = originalPayment(of: entry) {
            let counted = engine.isCounted(original)
            entry.amount = original.amount
            entry.face = original.face
            entry.refundOf = original.id
            entry.categoryID = original.categoryID
            entry.planID = original.planID
            entry.counting = counted ? .include : .exclude
            // 상품권 잔액이 돌아와야 하므로, 카드나 지갑이 알린 취소도 원래 낸 상품권으로 적는다.
            if prepaid(original.accountID) != nil || account(source)?.role == .wallet || source == nil {
                entry.accountID = original.accountID
            }
            return keep(entry.trade.title, counted ? .into : .none, "원래 결제를 찾아 되돌림")
        }
        // 일부만 취소했으면 원래 결제에서 그만큼만 되돌린다.
        if kind == .refund, parsed.isPartial, let original = partlyRefundable(entry) {
            let counted = engine.isCounted(original)
            if let face = original.face {
                entry.face = entry.amount
                entry.amount = Account.scale(original.amount, entry.amount, face)
            }
            entry.refundOf = original.id
            entry.categoryID = original.categoryID
            entry.planID = original.planID
            entry.counting = counted ? .include : .exclude
            entry.accountID = original.accountID
            return keep("부분 취소", counted ? .into : .none, "원래 결제 \(won(original.faceValue))에서 일부만 되돌림")
        }

        // 2. 사용자가 만든 예외 규칙이 가장 먼저다. 가게 이름에 없어도 알림 글에 단어가 있으면 맞는 것으로 본다.
        var probe = entry
        probe.memo = raw
        if let rule = engine.rule(for: probe) {
            // 합계에서 빼는 통장의 결제를 다른 앱이 먼저 알려 쓴 돈으로 기록했으면, 새로 넣지 않고 그것을 바로잡는다.
            if rule.action == .exclude, kind == .expense, source != nil, rule.accountID == source,
               let index = entries.lastIndex(where: {
                   $0.kind == .expense && $0.isAuto == true && $0.accountID != source && $0.faceValue == entry.faceValue
                       && !entry.merchant.isEmpty && !$0.merchant.isEmpty && Self.sameName($0.merchant, entry.merchant)
                       && abs($0.date.timeIntervalSince(now)) <= Self.nearby
               }) {
                entries[index].accountID = source
                entries[index].counting = .exclude
                entries[index].planID = nil
                return AutoResult(status: .recorded, title: "합계 제외", amount: entry.amount,
                                  note: "예외 규칙: 다른 앱이 먼저 알린 같은 결제를 합계에서 제외")
            }
            switch rule.action {
            case .ignore:
                return AutoResult(status: .ignored, title: "기록 안 함", amount: entry.amount, note: "예외 규칙으로 기록 안 함")
            case .transfer:
                entry.kind = .transfer
                return keep("내 통장 이동", .none, "예외 규칙: 내 통장 이동")
            case .exclude:
                entry.counting = .exclude
                return keep("합계 제외", .none, "예외 규칙: 합계에서 제외")
            }
        }

        if kind == .refund { return ask(.refund, nil, "원래 결제를 찾지 못함") }

        // 충전을 취소하고 돌려받은 돈은 수입이 아니다. 한 번 짝지은 취소는 bankMove 로 표시한다.
        if kind == .income, let index = entries.lastIndex(where: {
            $0.isChargeCancel && $0.isAuto == true && $0.bankMove == nil && $0.amount == entry.amount
                && abs($0.date.timeIntervalSince(now)) <= Self.nearby
        }) {
            entries[index].bankMove = true
            entry.kind = .transfer
            return keep("충전 취소 입금", .none, "상품권 충전 취소와 짝지음")
        }

        let close = entries.indices.filter {
            entries[$0].faceValue == entry.faceValue && abs(entries[$0].date.timeIntervalSince(now)) <= Self.nearby
        }

        // 3. 한 통장에서 나가고 다른 통장으로 들어온 돈은 지출도 수입도 아니다.
        if parsed.isBankMove || kind == .income {
            let opposite: EntryKind = kind == .income ? .expense : .income
            if let index = close.last(where: {
                entries[$0].kind == opposite && entries[$0].isAuto == true && entries[$0].planID == nil
                    && (opposite == .income || entries[$0].bankMove == true)
                    && !(source != nil && entries[$0].accountID == source)
            }) {
                guard source != nil, entries[index].accountID != nil else {
                    return ask(.transfer, entries[index].id, "내 통장끼리 옮긴 것일 수 있음")
                }
                entries[index].kind = .transfer
                entries[index].categoryID = nil
                return AutoResult(status: .recorded, title: "내 통장 이동", amount: entry.amount,
                                  note: "입금과 출금을 짝지어 내 통장 이동으로 바꿈")
            }
        }

        // 지갑과 카드 앱, 상품권과 등록 카드처럼 원래 두 번 알리는 조합은 가게가 같으면 하나로 본다.
        if kind == .expense, let index = close.last(where: {
            entries[$0].kind == .expense && layer(entries[$0].accountID) != layer(source)
                && Self.sameName(entries[$0].merchant, entry.merchant)
        }) {
            merge(source, into: index)
            return AutoResult(status: .recorded, title: entries[index].merchant, amount: entries[index].amount,
                              note: "같은 결제를 두 앱이 알려서 하나로 합침")
        }

        // 합계에서 빼는 통장의 결제를 다른 앱이 한 번 더 알린 것이면 넘어간다.
        if kind == .expense, !entry.merchant.isEmpty, let index = close.last(where: { index in
            let other = entries[index]
            return other.kind == .expense && other.isAuto == true && other.counting == .exclude && other.accountID != source
                && !other.merchant.isEmpty && Self.sameName(other.merchant, entry.merchant)
                && rules.contains { $0.action == .exclude && $0.accountID != nil && $0.accountID == other.accountID }
        }) {
            return AutoResult(status: .recorded, title: entries[index].merchant, amount: entry.amount,
                              note: "합계에서 뺀 결제를 다른 앱이 한 번 더 알려서 하나로 합침")
        }

        // 4. 같은 결제를 두 앱이 알렸을 수 있다. 정말 두 번 결제했을 수도 있어 지우지 않고 묻는다.
        if let index = close.last(where: { index in
            let other = entries[index]
            guard other.kind == kind else { return false }
            let sameAccount = source != nil && other.accountID == source
            let otherStore = !entry.merchant.isEmpty && !other.merchant.isEmpty
                && !Self.sameName(entry.merchant, other.merchant)
            return !(sameAccount && otherStore)
        }) {
            return ask(.duplicate, entries[index].id, "조금 전 거래와 같은 결제일 수 있음")
        }

        if !named.isEmpty, kind == .expense {
            return ask(.charge, nil, "상품권 충전인지 상품권으로 쓴 것인지 모름")
        }

        // 5. 카드값은 결제할 때 이미 셌다.
        if parsed.isCardBill { return ask(.cardBill, nil, "카드값으로 보임") }

        // 6. 예정된 수입·고정 지출과 이름이 맞으면 짝짓는다. 내 다른 통장에 매달 넣는 돈도 여기에 든다.
        let summary = engine.summary(at: now)
        let waiting = (kind == .income ? summary.incomes : summary.fixed)
            // 취소해서 0원이 된 것은 다시 낼 수 있다.
            .filter { ($0.actual ?? 0) == 0 }
        if let plan = waiting.first(where: {
            Self.mentions($0.item.name, in: raw) && abs($0.item.amount - entry.amount) * 2 <= $0.item.amount
        }) {
            entry.planID = plan.id
            return keep(plan.item.name, kind == .income ? .into : .out, "‘\(plan.item.name)’와 짝지음")
        }
        // 7. 내 다른 통장 이름이 나오면 이동일 수 있다.
        // 모아 보는 앱의 제목이 은행 이름뿐이면 옮긴 곳이 아니라 어느 은행의 알림인지 적은 것이다.
        var lines = raw.components(separatedBy: "\n")
        if !app.isEmpty, lines.count > 1, accounts.contains(where: { $0.aliases.contains(lines[0].trimmingCharacters(in: .whitespaces)) }) {
            lines.removeFirst()
        }
        let content = lines.joined(separator: "\n")
        if parsed.isBankMove || kind == .income,
           accounts.contains(where: { $0.id != source && source != nil && $0.role == nil && Self.mentions($0.name, in: content) }) {
            return ask(.transfer, nil, "내 다른 통장 이름이 있음")
        }

        let days: Double = kind == .income ? 5 : 3
        if let plan = waiting.first(where: {
            let gap = abs($0.item.amount - entry.amount)
            let similar = kind == .income ? gap * 10 <= $0.item.amount * 3 : gap == 0
            return similar && abs($0.date.timeIntervalSince(now)) <= days * 86_400
        }) {
            return ask(.plan, plan.id, "‘\(plan.item.name)’일 수 있음")
        }

        // 8. 평범한 거래.
        if kind == .expense { classify(&entry) }
        let category = categories.first { $0.id == entry.categoryID }?.name
        let title = entry.merchant.isEmpty ? entry.trade.title : entry.merchant
        let words = ["기록함", entry.trade.title, category].compactMap { $0 }.joined(separator: " · ")
        return keep(title, kind == .income ? .into : .out, words + (entry.merchant.isEmpty ? " (이름은 못 읽음)" : "")
            + (entry.face.map { " · 상품권 \(won($0)), 실제 부담 \(won(entry.amount))" } ?? ""))
    }

    // MARK: 확인함에서 고르기

    func choices(for item: InboxItem) -> [InboxChoice] {
        guard item.amount != nil else { return [.drop] }
        switch item.reason {
        case .duplicate: return [.same, .record]
        case .refund: return [.record, .drop]
        case .cardBill: return [.cardBill, .record, .drop]
        case .transfer: return [.transfer, .record, .drop]
        case .plan:
            let known = (incomes + fixed).contains { $0.id == item.relatedID }
            return known ? [.plan, .record, .drop] : [.record, .drop]
        case .unreadable: return [.record, .drop]
        case .account:
            let known = accounts.filter { item.candidates?.contains($0.id) == true }
            return known.isEmpty ? [.record, .drop] : known.map { .from($0.id) } + [.drop]
        case .charge:
            let named = vouchers(in: item.raw)
            return (named.isEmpty ? accounts.filter(\.isPrepaid) : named).map { .charge($0.id) } + [.record, .drop]
        case .balance:
            guard let id = item.accountID, prepaid(id) != nil else { return [.drop] }
            return item.kind == .expense ? [.record, .drop] : [.charge(id), .bonus, .drop]
        }
    }

    /// category 를 주면 자동으로 고른 분류 대신 그것을 쓴다. .some(nil) 은 미분류다.
    mutating func resolve(_ id: UUID, as choice: InboxChoice, remember: Bool = false, category: UUID?? = .none) {
        guard let index = inbox.firstIndex(where: { $0.id == id }) else { return }
        let item = inbox.remove(at: index)
        if choice == .same, let index = entries.firstIndex(where: { $0.id == item.relatedID }),
           layer(entries[index].accountID) != layer(item.accountID) { merge(item.accountID, into: index) }
        guard choice != .drop, choice != .same else { return }
        // 어느 통장인지 알았으므로 처음부터 다시 처리한다. 예외 규칙과 고정 지출도 그대로 따른다.
        if case .from(let id) = choice {
            if let account = account(id) { _ = receive(item.raw, account: account.name, from: item.app ?? "", at: item.date) }
            return
        }
        var entry = draft(for: item)
        if let category, entry.kind == .expense, category != entry.categoryID {
            entry.categoryID = category
            entry.picked = true
        }
        if item.reason == .balance, let id = item.accountID, let gap = item.amount {
            let now = voucherBalance(id).face
            switch choice {
            case .record: fixVoucher(id, to: now - gap, as: .spent, at: item.date)
            case .charge: fixVoucher(id, to: now + gap, as: .charged, at: item.date)
            case .bonus: fixVoucher(id, to: now + gap, as: .bonus, at: item.date)
            default: break
            }
            return
        }
        if case .charge(let id) = choice, let account = prepaid(id) {
            entries.append(chargeEntry(
                account, paid: entry.amount, face: account.face(for: entry.amount), from: item.accountID, at: item.date))
            return
        }
        switch choice {
        case .transfer:
            if let index = entries.firstIndex(where: { $0.id == item.relatedID }) {
                // 이미 기록한 쪽을 이동으로 바꾸면 한 번만 남는다.
                entries[index].kind = .transfer
                entries[index].categoryID = nil
                return
            }
            entry.kind = .transfer
        case .cardBill:
            entry.type = .cardBill
            entry.counting = .exclude
            if remember, canRemember(item), !rules.contains(where: { $0.trimmedKeyword == entry.merchant && $0.accountID == item.accountID }) {
                rules.append(ExclusionRule(
                    accountID: item.accountID, direction: .outgoing, keyword: entry.merchant, action: .exclude))
            }
        case .plan: entry.planID = item.relatedID
        // 카드값이 아니라고 했으므로 지출로 센다.
        case .record where entry.type == .cardBill: entry.type = .withdrawal
        default: break
        }
        if entry.kind == .transfer || entry.kind == .income { entry.categoryID = nil }
        entries.append(priced(entry))
    }

    // MARK: 상품권

    private static func plausible(_ paid: Int, for face: Int) -> Bool { paid <= face && paid * 2 >= face }

    /// 두 알림이 한 결제를 알리는 조합인지 가르는 값.
    private func layer(_ id: UUID?) -> AccountRole? { account(id)?.role }

    /// 먼저 기록한 결제에 두 번째 알림의 카드를 반영한다. 돈이 실제로 빠진 쪽을 남긴다.
    private mutating func merge(_ source: UUID?, into index: Int) {
        guard let new = account(source), new.role != .wallet, prepaid(entries[index].accountID) == nil else { return }
        entries[index].accountID = new.id
        // 이 결제는 아직 상품권 잔액에 들어 있지 않으므로 그대로 새로 계산하면 된다.
        entries[index] = priced(entries[index])
    }

    /// 같은 말을 두 상품권에 적어 두면 둘 다 나오고, 어느 것인지 확인함에서 묻는다.
    private func vouchers(in raw: String) -> [Account] {
        accounts.filter { account in
            account.isPrepaid && account.aliases.contains { Self.mentions($0, in: raw) }
        }
    }

    private func chargeEntry(_ account: Account, paid: Int, face: Int, from source: UUID?, at date: Date) -> LedgerEntry {
        LedgerEntry(date: date, kind: .transfer, amount: paid, merchant: account.name + " 충전",
                    accountID: source, isAuto: true, face: face, chargeTo: account.id)
    }

    private func chargeCancelEntry(_ account: Account, paid: Int, face: Int, at date: Date) -> LedgerEntry {
        LedgerEntry(date: date, kind: .transfer, amount: paid, merchant: account.name + " 충전 취소",
                    accountID: account.id, isAuto: true, face: face)
    }

    /// 90일 안에 같은 금액을 충전했고 아직 취소되지 않은 기록.
    private func originalCharge(of account: Account, face: Int, at now: Date) -> LedgerEntry? {
        let used = Set(entries.compactMap(\.refundOf))
        return entries.filter {
            $0.isCharge && $0.chargeTo == account.id && $0.face == face && !used.contains($0.id)
                && $0.date <= now && now.timeIntervalSince($0.date) <= 90 * 86_400
        }.max { $0.date < $1.date }
    }

    private mutating func charge(_ account: Account, face: Int, amounts: [Int], at now: Date) -> AutoResult {
        let title = account.name + " 충전"
        let listed = amounts.filter { $0 != face && Self.plausible($0, for: face) }
        let paid = listed.count == 1 ? listed[0] : account.price(of: face)
        func done(_ amount: Int, _ note: String) -> AutoResult {
            AutoResult(status: .recorded, title: title, amount: amount, note: note)
        }
        let close = entries.indices.filter { entries[$0].isAuto == true && abs(entries[$0].date.timeIntervalSince(now)) <= Self.nearby }
        // 통장 알림으로 먼저 기록한 충전이면 정확한 충전 금액만 채운다.
        if let index = close.last(where: {
            entries[$0].chargeTo == account.id && entries[$0].accountID != nil && Self.plausible(entries[$0].amount, for: face)
        }) {
            entries[index].face = face
            return done(entries[index].amount, "통장 출금과 짝지음 · \(won(face)) 충전")
        }
        // 이름 없이 지출로 기록된 출금이 충전한 돈이었다면 충전으로 바꾼다.
        if let index = close.last(where: {
            entries[$0].kind == .expense && entries[$0].bankMove == true && entries[$0].planID == nil && entries[$0].amount == paid
        }) {
            let source = entries[index].accountID
            var entry = chargeEntry(account, paid: paid, face: face, from: source, at: entries[index].date)
            entry.id = entries[index].id
            entries[index] = entry
            return done(paid, "통장 출금을 상품권 충전으로 바꿈 · \(won(face)) 충전")
        }
        entries.append(chargeEntry(account, paid: paid, face: face, from: nil, at: now))
        return done(paid, listed.count == 1 ? "\(won(face)) 충전" : "\(won(face)) 충전 · 낸 돈은 할인 \(account.discount ?? 0)%로 계산함")
    }

    private mutating func checkBalance(of account: Account, shown: Int, known: Bool, raw: String, at now: Date) {
        // 아직 확인하지 않은 결제가 있으면 차이가 나는 것이 당연하다.
        guard !inbox.contains(where: { $0.accountID == account.id && $0.reason != .balance }) else { return }
        inbox.removeAll { $0.reason == .balance && $0.accountID == account.id }
        let gap = shown - voucherBalance(account.id).face
        guard gap != 0, abs(gap) <= Self.maxAmount else { return }
        if !known, gap > 0 {
            // 처음 받은 알림이면 앱을 쓰기 전부터 있던 잔액이다.
            fixVoucher(account.id, to: shown, as: .charged, at: now)
            return
        }
        inbox.append(InboxItem(
            date: now, raw: raw, reason: .balance, amount: abs(gap), kind: gap < 0 ? .expense : .income,
            merchant: account.name, accountID: account.id))
    }

    /// 카드 이름만으로 규칙을 만들면 그 카드로 한 결제까지 모두 빠진다. 돈이 나간 통장을 알 때만 기억한다.
    func canRemember(_ item: InboxItem) -> Bool {
        item.reason == .cardBill && item.accountID != nil && !item.merchant.isEmpty
    }

    /// 원래 충전을 찾지 못한 상품권 충전 취소.
    func isChargeCancel(_ item: InboxItem) -> Bool {
        item.reason == .refund && prepaid(item.accountID) != nil && PaymentParser.parse(item.raw).isChargeCancel
    }

    /// 확인함 항목으로 만든 거래. 금액을 모르면 직접 채울 수 있게 0으로 둔다.
    func draft(for item: InboxItem) -> LedgerEntry {
        if isChargeCancel(item), let account = prepaid(item.accountID), let face = item.amount {
            return chargeCancelEntry(account, paid: account.price(of: face), face: face, at: item.date)
        }
        if item.reason == .duplicate, let same = entries.first(where: { $0.id == item.relatedID }), same.isCharge,
           let account = prepaid(same.chargeTo), let face = item.amount {
            return chargeEntry(account, paid: account.price(of: face), face: face, from: nil, at: item.date)
        }
        var entry = LedgerEntry(date: item.date, kind: item.kind, amount: item.amount ?? 0, merchant: item.merchant,
                                accountID: item.accountID, isAuto: true,
                                bankMove: item.type?.isBankMove == true ? true : nil, type: item.type)
        if item.kind != .income { classify(&entry) }
        return entry
    }

    /// 가게 이름으로 분류를 고른다. 체크카드는 결제해도 "출금"으로 알리므로, 아는 가게면 결제로 본다.
    private func classify(_ entry: inout LedgerEntry) {
        guard entry.type != .sent, entry.type != .cash, entry.type != .cardBill else {
            entry.categoryID = rememberedCategory(for: entry.merchant, pickedOnly: true)
            return
        }
        entry.categoryID = suggestedCategory(for: entry.merchant)
        if entry.type == .withdrawal, entry.categoryID != nil { entry.type = .payment }
    }

    // MARK: 찾기

    /// 자동화에서 고른 이름이 먼저다. 없으면 알림 글에서 하나만 나올 때 그 통장으로 본다.
    private func findAccount(named name: String?, in raw: String) -> UUID? {
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
           let account = accounts.first(where: { account in
               account.aliases.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
           }) {
            return account.id
        }
        if case .one(let account) = subject(of: raw) { return account.id }
        return nil
    }

    private enum Subject { case one(Account), none, unclear }

    /// 알림이 어느 카드·통장의 거래를 알리는지 글에서 찾는다. 제목을 먼저 보고, 끝번호를 이름보다 믿는다.
    /// "가에서 나로 이체"의 나처럼 돈을 받는 쪽은 뺀다. 이 앱에 잇지 않은 통장이 분명하게 적혀 있으면 그것을 쓴다.
    private func subject(of raw: String, linked: [Account] = []) -> Subject {
        struct Hit { var account: Account; var range: NSRange; var isNumber: Bool; var isSource: Bool }
        let incoming = raw.range(of: "입금|받았|받음", options: .regularExpression) != nil
        let sending = raw.range(of: "이체|송금|보냈|보내|출금", options: .regularExpression) != nil
            && raw.range(of: "입금|받았|받음|결제", options: .regularExpression) == nil
        func hits(in part: String) -> [Hit] {
            let text = part as NSString
            var all: [Hit] = []
            for account in accounts {
                for name in account.aliases {
                    guard let pattern = Self.pattern(name),
                          let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { continue }
                    for match in regex.matches(in: part, range: NSRange(location: 0, length: text.length)) {
                        let range = match.range(at: 2), end = range.location + range.length
                        let after = text.substring(from: end), before = text.substring(to: range.location)
                        if sending, Self.isReceiver(before: before, after: after) { continue }
                        // "김하늘 → 내 통장" 입금이면 화살표 앞이 보낸 쪽이다.
                        if incoming, !sending, after.range(of: #"^( ?통장| ?카드| ?계좌)?[^가-힣A-Za-z\n]{0,10}(→|->|⇒|▶)"#, options: .regularExpression) != nil { continue }
                        all.append(Hit(account: account, range: range, isNumber: name.allSatisfy(\.isNumber),
                                       isSource: after.range(of: "^[^가-힣A-Za-z\\n]{0,8}(통장|카드|은행|뱅크)?[^가-힣A-Za-z\\n]{0,8}에서", options: .regularExpression) != nil))
                    }
                }
            }
            // "한빛카드"에 "한빛"이 걸린 것은 뺀다.
            return all.filter { hit in
                !all.contains { $0.account.id != hit.account.id && $0.range.length > hit.range.length
                    && NSIntersectionRange($0.range, hit.range).length == hit.range.length }
            }
        }
        func pick(_ hits: [Hit]) -> [Account] {
            let numbers = hits.filter(\.isNumber), sources = hits.filter(\.isSource)
            let best = !numbers.isEmpty ? numbers : !sources.isEmpty ? sources : hits
            return accounts.filter { account in best.contains { $0.account.id == account.id } }
        }
        let lines = raw.components(separatedBy: "\n"), title = lines.first ?? ""
        let top = hits(in: title), body = hits(in: lines.dropFirst().joined(separator: "\n"))
        // 적힌 끝번호가 등록한 끝번호와 다르면 다른 통장이다.
        let numbers = Self.endings(in: raw, skippingReceiver: sending)
        func fits(_ account: Account) -> Bool {
            let known = account.aliases.filter { $0.count == 4 && $0.allSatisfy(\.isNumber) }
            return known.isEmpty || numbers.isEmpty || known.contains(where: numbers.contains)
        }
        let titled = pick(top), named = pick(body)
        var found = titled.count == 1 ? titled : titled.isEmpty ? named : pick(top + body)
        if titled.count == 1, named.count == 1, titled[0].id != named[0].id {
            // 제목이 앱 이름뿐이고 본문에 다른 카드가 끝번호나 "에서"로 분명하면 본문이 맞다.
            if !top.contains(where: \.isNumber), body.contains(where: { $0.isNumber || $0.isSource }) { found = named }
            else if linked.count > 1, !top.contains(where: \.isNumber) { return .unclear }
        }
        if found.count == 1 {
            guard fits(found[0]) else { return .unclear }
            if linked.isEmpty || linked.contains(where: { $0.id == found[0].id }) { return .one(found[0]) }
            // 잇지 않은 통장은 제목이나 끝번호, "에서"로 분명할 때만 따른다. 돈을 보낸 상대일 수도 있다.
            let clear = titled.count == 1 || body.contains { $0.account.id == found[0].id && ($0.isNumber || $0.isSource) }
            if clear { return .one(found[0]) }
        } else if found.count > 1, linked.count != 1 { return .unclear }
        if linked.count == 1, !fits(linked[0]) { return .unclear }
        return .none
    }

    /// "나에게", "나(1234)로"처럼 뒤에 붙은 말이나 앞의 화살표로 받는 쪽인지 본다.
    private static func isReceiver(before: String, after: String) -> Bool {
        after.range(of: #"^(통장|카드|은행|뱅크)?[^가-힣A-Za-z\n]{0,10}(통장|계좌)?(으로|로|에게|께)"#, options: .regularExpression) != nil
            || before.range(of: #"(→|->|⇒|▶) ?$"#, options: .regularExpression) != nil
    }

    /// "(1234)", "*1234"처럼 적힌 계좌·카드 끝번호.
    private static func endings(in raw: String, skippingReceiver: Bool) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"[(\[*]([0-9]{4})(?![0-9,.]| ?원)"#) else { return [] }
        let text = raw as NSString
        return regex.matches(in: raw, range: NSRange(location: 0, length: text.length)).compactMap { match in
            let after = text.substring(from: match.range.location + match.range.length)
            if skippingReceiver, isReceiver(before: "", after: after) { return nil }
            return text.substring(with: match.range(at: 1))
        }
    }

    /// 낱말의 처음에 나올 때만 맞다고 본다. "사과"는 "사과나무"와 다르다. "여행통장"과 "여행 통장"은 같다.
    private static func mentions(_ name: String, in raw: String) -> Bool {
        guard let pattern = pattern(name) else { return false }
        return raw.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func pattern(_ name: String) -> String? {
        let name = name.filter { !$0.isWhitespace }
        guard name.count >= 2 else { return nil }
        let letters = name.map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: " ?")
        // 끝번호 "1234"가 "12345"나 "1,234원"에 맞으면 안 된다.
        let digits = name.allSatisfy(\.isNumber) ? "(?![0-9,.]| ?원)" : ""
        return #"(^|[^가-힣A-Za-z0-9])("# + letters + ")" + digits
            + #"(?=$|[^가-힣A-Za-z]|으?로|에서|은행|뱅크|카드|통장|머니|페이|상품권|이|가|을|를)"#
    }

    private static func sameName(_ a: String, _ b: String) -> Bool {
        let a = a.replacingOccurrences(of: " ", with: "").lowercased()
        let b = b.replacingOccurrences(of: " ", with: "").lowercased()
        return a == b || (min(a.count, b.count) >= 2 && (a.contains(b) || b.contains(a)))
    }

    /// 90일 안에 같은 가게에서 결제했고, 아직 돌려받지 않은 돈이 취소 금액 이상 남은 거래.
    private func partlyRefundable(_ refund: LedgerEntry) -> LedgerEntry? {
        let back = Dictionary(grouping: entries.filter { $0.refundOf != nil }, by: \.refundOf!)
            .mapValues { $0.reduce(0) { $0 + $1.faceValue } }
        return entries.filter { entry in
            entry.kind == .expense && entry.faceValue - (back[entry.id] ?? 0) >= refund.amount
                && entry.date <= refund.date && refund.date.timeIntervalSince(entry.date) <= 90 * 86_400
                && !entry.merchant.isEmpty && !refund.merchant.isEmpty && Self.sameName(entry.merchant, refund.merchant)
        }.max { ($0.accountID == refund.accountID ? 1 : 0, $0.date) < ($1.accountID == refund.accountID ? 1 : 0, $1.date) }
    }

    /// 90일 안에 같은 금액으로 결제했고 아직 취소되지 않은 거래.
    private func originalPayment(of refund: LedgerEntry) -> LedgerEntry? {
        let used = Set(entries.compactMap(\.refundOf))
        return entries.filter { entry in
            entry.kind == .expense && entry.faceValue == refund.amount && !used.contains(entry.id)
                && entry.date <= refund.date && refund.date.timeIntervalSince(entry.date) <= 90 * 86_400
                && !entry.merchant.isEmpty && !refund.merchant.isEmpty && Self.sameName(entry.merchant, refund.merchant)
        }.max { ($0.accountID == refund.accountID ? 1 : 0, $0.date) < ($1.accountID == refund.accountID ? 1 : 0, $1.date) }
    }
}
