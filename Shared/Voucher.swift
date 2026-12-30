import Foundation

/// 카드·통장의 성격.
enum AccountRole: String, Codable, CaseIterable, Identifiable {
    /// 상품권처럼 미리 충전해서 쓰는 것.
    case prepaid
    /// 다른 카드로 낸 결제를 한 번 더 알려 주는 앱(애플 지갑).
    case wallet
    var id: String { rawValue }
}

extension Account {
    var isPrepaid: Bool { role == .prepaid }

    /// 알림 글에서 이 이름을 찾을 때 쓰는 말들.
    var aliases: [String] {
        [name] + (keywords ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// face 원어치를 충전할 때 내는 돈.
    func price(of face: Int) -> Int { Self.scale(face, 100 - (discount ?? 0), 100) }
    /// paid 원을 내면 충전되는 금액. 저장할 수 있는 가장 큰 금액을 넘지 않는다.
    func face(for paid: Int) -> Int { min(Self.scale(paid, 100, max(1, 100 - (discount ?? 0))), LedgerData.maxAmount) }

    static func scale(_ value: Int, _ up: Int, _ down: Int) -> Int {
        Int((Double(value) * Double(up) / Double(down)).rounded())
    }
}

extension LedgerEntry {
    /// 가게에서 결제한 금액. 상품권이면 할인 전 금액이다.
    var faceValue: Int { face ?? amount }
    var isCharge: Bool { kind == .transfer && chargeTo != nil }
    /// 충전을 취소해 상품권에서 빠진 돈.
    var isChargeCancel: Bool { kind == .transfer && chargeTo == nil && face != nil }
}

/// 상품권에 남은 금액과, 그만큼을 충전하며 실제로 낸 돈.
struct VoucherBalance: Equatable {
    var face = 0
    var paid = 0
}

enum VoucherFix { case spent, charged, bonus }

extension LedgerData {
    func account(_ id: UUID?) -> Account? { id.flatMap { id in accounts.first { $0.id == id } } }
    func prepaid(_ id: UUID?) -> Account? { account(id).flatMap { $0.isPrepaid ? $0 : nil } }

    func voucherBalance(_ id: UUID) -> VoucherBalance {
        var balance = VoucherBalance()
        for entry in entries {
            guard let face = entry.face else { continue }
            if entry.isCharge, entry.chargeTo == id {
                balance.face += face
                balance.paid += entry.amount
            } else if entry.accountID == id, entry.kind == .expense || entry.isChargeCancel {
                balance.face -= face
                balance.paid -= entry.amount
            } else if entry.accountID == id, entry.kind == .refund {
                balance.face += face
                balance.paid += entry.amount
            }
        }
        return balance
    }

    /// 상품권으로 face 원을 냈을 때 실제 부담한 돈.
    /// 할인율이 다른 충전이 섞이면 평균으로 계산한다. 기록된 잔액이 모자라면 설정한 할인율을 쓴다.
    func voucherCost(_ face: Int, from account: Account) -> Int {
        let left = voucherBalance(account.id)
        let covered = min(face, max(0, left.face))
        guard covered > 0 else { return account.price(of: face) }
        let paid = min(max(0, left.paid), left.face)
        return Account.scale(paid, covered, left.face) + account.price(of: face - covered)
    }

    /// 상품권 결제면 상품권 금액을 따로 적고, 지출 금액은 실제 부담한 돈으로 바꾼다.
    func priced(_ entry: LedgerEntry) -> LedgerEntry {
        var entry = entry
        guard entry.face == nil, entry.kind == .expense || entry.kind == .refund,
              let account = prepaid(entry.accountID) else { return entry }
        entry.face = entry.amount
        entry.amount = voucherCost(entry.amount, from: account)
        return entry
    }

    /// 실제 앱에 보이는 잔액에 맞춘다. 모자란 만큼은 놓친 결제로, 남는 만큼은 충전이나 적립으로 기록한다.
    mutating func fixVoucher(_ id: UUID, to actual: Int, as fix: VoucherFix, at date: Date = Date()) {
        guard let account = prepaid(id) else { return }
        let gap = actual - voucherBalance(id).face
        guard abs(gap) <= Self.maxAmount else { return }
        inbox.removeAll { $0.reason == .balance && $0.accountID == id }
        switch fix {
        case .spent:
            guard gap < 0 else { return }
            entries.append(priced(LedgerEntry(
                date: date, kind: .expense, amount: -gap, merchant: account.name + " 사용", accountID: id)))
        case .charged, .bonus:
            guard gap > 0 else { return }
            entries.append(LedgerEntry(
                date: date, kind: .transfer, amount: fix == .bonus ? 0 : account.price(of: gap),
                merchant: account.name + (fix == .bonus ? " 적립" : " 충전"), face: gap, chargeTo: id))
        }
    }
}
