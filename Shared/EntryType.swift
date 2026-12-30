import Foundation

/// 내역에 보이는 거래 종류. 계산은 네 가지 큰 갈래(EntryKind)로 하고, 화면에는 이 이름으로 구별해 보여준다.
enum EntryType: String, Codable, CaseIterable, Identifiable {
    case payment, sent, withdrawal, cash, autopay, cardBill
    case deposit, received, interest, cashback
    case cancel, refund, moveCancel
    case move, charge, chargeCancel
    var id: String { rawValue }

    var title: String {
        switch self {
        case .payment: "결제"
        case .sent: "송금"
        case .withdrawal: "출금"
        case .cash: "현금 인출"
        case .autopay: "자동이체"
        case .cardBill: "카드값"
        case .deposit: "입금"
        case .received: "받은 송금"
        case .interest: "이자"
        case .cashback: "캐시백"
        case .cancel: "결제 취소"
        case .refund: "환불"
        case .moveCancel: "송금 취소"
        case .move: "내 통장 이동"
        case .charge: "상품권 충전"
        case .chargeCancel: "충전 취소"
        }
    }

    var kind: EntryKind {
        switch self {
        case .payment, .sent, .withdrawal, .cash, .autopay, .cardBill: .expense
        case .deposit, .received, .interest, .cashback: .income
        case .cancel, .refund, .moveCancel: .refund
        case .move, .charge, .chargeCancel: .transfer
        }
    }

    var symbol: String {
        switch self {
        case .payment: "creditcard"
        case .sent: "paperplane"
        case .withdrawal: "arrow.up.circle"
        case .cash: "banknote"
        case .autopay: "arrow.triangle.2.circlepath"
        case .cardBill: "creditcard.trianglebadge.exclamationmark"
        case .deposit: "arrow.down.circle"
        case .received: "person.crop.circle.badge.plus"
        case .interest: "percent"
        case .cashback: "gift"
        case .cancel, .refund, .moveCancel: "arrow.uturn.backward.circle"
        case .move: "arrow.left.arrow.right"
        case .charge: "plus.circle"
        case .chargeCancel: "minus.circle"
        }
    }

    /// 가게 결제가 아니라 통장에서 바로 나간 돈.
    var isBankMove: Bool { [.sent, .withdrawal, .cash, .autopay, .cardBill].contains(self) }
    /// 여러 개를 한꺼번에 바꿀 때 고를 수 있는 종류. 충전은 어느 상품권인지 알아야 해서 뺀다.
    static var pickable: [EntryType] { allCases.filter { $0 != .charge && $0 != .chargeCancel } }
}

extension LedgerEntry {
    /// 저장된 종류가 없거나 갈래가 바뀌었으면 갈래에 맞는 이름으로 보여준다.
    var trade: EntryType {
        if let type, type.kind == kind, kind != .transfer { return type }
        switch kind {
        case .expense: return bankMove == true ? .withdrawal : .payment
        case .income: return .deposit
        case .refund: return .cancel
        case .transfer: return isCharge ? .charge : isChargeCancel ? .chargeCancel : .move
        }
    }

    /// 종류를 바꾸면서 맞지 않게 되는 값을 정리한다.
    mutating func setTrade(_ new: EntryType) {
        guard new != trade else { return }
        let voucherMove = isCharge || isChargeCancel
        if voucherMove {
            if new != .charge { chargeTo = nil }
            face = nil
        } else if new.kind == .income || new.kind == .transfer {
            // 상품권 결제였으면 가게에서 낸 금액으로 되돌린다.
            amount = faceValue
            face = nil
        }
        if new.kind != kind { planID = nil }
        if new.kind != .refund { refundOf = nil }
        if new.kind == .income || new.kind == .transfer { categoryID = nil }
        kind = new.kind
        type = new.kind == .transfer ? nil : new
        bankMove = new.isBankMove ? true : nil
    }
}

/// 내역에서 여러 거래를 골라 한꺼번에 바꾸는 것.
enum BulkChange: Equatable {
    case category(UUID?), type(EntryType), account(UUID?), counting(Counting)
}

extension LedgerData {
    /// 바꿀 수 없는 거래(예: 입금의 분류)는 그대로 두고, 바꾼 개수를 돌려준다.
    @discardableResult
    mutating func edit(_ ids: Set<UUID>, _ change: BulkChange) -> Int {
        var count = 0
        for index in entries.indices where ids.contains(entries[index].id) {
            var entry = entries[index]
            let spending = entry.kind == .expense || entry.kind == .refund
            switch change {
            case .category(let id):
                guard spending else { continue }
                entry.categoryID = id
                entry.picked = true
            case .type(let type):
                entry.setTrade(type)
                entry = priced(entry, at: index)
            case .account(let id):
                if entry.isChargeCancel || (entry.isCharge && prepaid(id) != nil) { continue }
                if entry.accountID != id, spending {
                    entry.amount = entry.faceValue
                    entry.face = nil
                }
                entry.accountID = id
                entry = priced(entry, at: index)
            case .counting(let counting):
                guard entry.kind != .transfer else { continue }
                entry.counting = counting
            }
            entries[index] = entry
            count += 1
        }
        return count
    }

    /// 이미 기록된 자신은 상품권 잔액에서 빼고 계산한다.
    private func priced(_ entry: LedgerEntry, at index: Int) -> LedgerEntry {
        guard entry.face == nil, prepaid(entry.accountID) != nil else { return entry }
        var others = self
        others.entries.remove(at: index)
        return others.priced(entry)
    }
}
