import ActivityKit
import AppIntents
import UIKit
import UserNotifications

/// 단축어 자동화가 부르는 동작. 앱을 열지 않고 실행된다.
/// 잠긴 폰에서 음성으로 부르지 못하도록 Siri 문구는 등록하지 않고, 남은 돈도 돌려주지 않는다.
struct RecordPaymentIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "결제 알림 기록"
    static var description = IntentDescription("받은 결제 알림을 가계부에 기록하고 다이나믹 아일랜드에 보여줍니다.")
    static var openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "알림 내용")
    var text: String

    @Parameter(title: "보낸 앱", description: "알림의 앱 ID입니다. 가계부에서 어느 카드·통장인지 고릅니다.")
    var app: String?

    @Parameter(title: "카드·통장", optionsProvider: AccountNames())
    var account: String?

    @Parameter(title: "자동으로 숨기기(초, 0은 유지)", default: 10, inclusiveRange: (0, 20))
    var hideAfter: Int

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$text) 기록") {
            \.$app
            \.$account
            \.$hideAfter
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let message = try await NoticeRecorder.run(text, account: account, app: app, hideAfter: hideAfter)
        return .result(value: message)
    }
}

struct AccountNames: DynamicOptionsProvider {
    @MainActor
    func results() async throws -> [String] {
        LedgerStore.shared.reloadIfNeeded()
        return LedgerStore.shared.data.accounts.map(\.name)
    }
}

enum NoticeError: LocalizedError {
    case notSaved
    var errorDescription: String? { "가계부를 저장하지 못했습니다. 아이폰 잠금을 풀고 앱을 한 번 열어 주세요." }
}

/// 알림 한 개를 가계부에 넣고, 받은 기록을 남기고, 아일랜드에 보여준다.
@MainActor
enum NoticeRecorder {
    /// pretend 이면 가계부를 바꾸지 않고 표시만 시험한다.
    @discardableResult
    static func run(_ text: String, account: String? = nil, app: String? = nil, hideAfter: Int = 0, pretend: Bool = false,
                    store: LedgerStore = .shared) async throws -> String {
        store.reloadIfNeeded()
        let now = Date()
        // 결제 알림은 짧다. 비정상적으로 긴 글이 앱을 멈추게 하지 않도록 자른다.
        let text = String(text.prefix(PaymentParser.maxLength))
        // 만료 알림이 늦어져도 결제 기록은 기다리지 않는다.
        Task { await ExpiryReminder.schedule() }
        let before = store.engine.summary(at: now)

        var next = store.data
        let result = next.receive(text, account: account, app: app, at: now)
        let saved = pretend || next == store.data || store.update { $0 = next }
        let after = BudgetEngine(data: next).summary(at: now)

        let parsed = PaymentParser.parse(
            text, accountNames: next.accounts.flatMap(\.aliases),
            fromWallet: next.accounts.contains { $0.role == .wallet && ($0.name == account || app.map($0.isLinked) == true) })
        let record = ProbeRecord(
            date: now, raw: result.status == .ignored ? PaymentParser.masked(text)
                : parsed.amount == nil ? PaymentParser.maskedCodes(text) : PaymentParser.maskedAccounts(text), amount: parsed.amount, kind: parsed.kind,
            wasLocked: !UIApplication.shared.isProtectedDataAvailable, note: !saved ? "가계부를 저장하지 못해 기록하지 못함. 직접 적어 주세요."
                : (pretend ? "시험: " : "") + result.note)
        // 받은 기록은 점검용이라 실패해도 가계부 기록과 표시는 계속한다.
        try? ProbeStore.add(record)
        guard saved else { throw NoticeError.notSaved }
        guard result.status != .ignored else { return result.note }

        let steps = PaymentAttributes.steps(result, before: before, after: after)
        let state = steps[steps.count - 1]
        var display: String, shown: Int?
        do {
            (display, shown) = try await PaymentDisplay.show(steps)
        } catch {
            display = "아일랜드 실패: \(error.localizedDescription)"
            display += await PaymentDisplay.notify(state) ? " → 알림으로 대체" : " → 알림도 실패"
        }
        try? ProbeStore.setDisplay(display, for: record.id)
        if hideAfter > 0, let shown { await PaymentDisplay.hide(after: hideAfter, turn: shown) }
        return result.note
    }
}

@MainActor
enum PaymentDisplay {
    /// 연달아 온 결제가 서로의 움직임을 덮어쓰지 않게 하는 번호.
    private static var turn = 0

    /// 이미 떠 있으면 새로 만들지 않고 고쳐 쓴다. 두 번째를 시작하면 실패한다는 보고가 있다.
    static func show(_ steps: [PaymentAttributes.ContentState]) async throws -> (String, turn: Int?) {
        guard let last = steps.last else { return ("표시할 내용 없음", nil) }
        turn += 1
        let mine = turn
        // 동작 줄이기를 켰으면 마지막 모습만 보여준다.
        let steps = UIAccessibility.isReduceMotionEnabled ? [last] : steps
        let alert = AlertConfiguration(
            title: "\(last.title) \(last.amount)", body: "남은 돈 \(last.remaining)", sound: .default)
        let opening = ActivityContent(state: steps[0].opening, staleDate: nil)

        let current = Activity<PaymentAttributes>.activities.first { $0.activityState == .active }
        let activity = try current ?? Activity.request(attributes: PaymentAttributes(), content: opening, pushType: nil)
        if current != nil { await activity.update(opening) }
        try? await Task.sleep(for: .milliseconds(300))
        for (index, step) in steps.enumerated() {
            guard mine == turn else { break }
            let content = ActivityContent(state: step, staleDate: nil)
            if index == 0 {
                // 펼치라는 요청은 내용이 바뀌는 갱신에 실어야 한다. 바로 뒤에 다른 갱신이 오면 묻힐 수 있어 넉넉히 기다린다.
                await activity.update(content, alertConfiguration: alert)
                if steps.count > 1 { try? await Task.sleep(for: .milliseconds(1500)) }
            } else {
                await activity.update(content)
            }
        }
        return (current == nil ? "아일랜드 새로 시작" : "아일랜드 갱신", mine)
    }

    /// 홈 화면에서 움직임을 볼 수 있게 아일랜드만 미리 띄운다.
    static func prepare(_ summary: BudgetSummary) throws {
        guard Activity<PaymentAttributes>.activities.allSatisfy({ $0.activityState != .active }) else { return }
        let state = PaymentAttributes.ContentState(
            title: "", amount: "", remaining: won(summary.remaining), daily: summary.dailyText,
            level: moneyLevel(remaining: summary.remaining, total: summary.free),
            mood: .forMoney(remaining: summary.remaining, total: summary.free))
        _ = try Activity.request(
            attributes: PaymentAttributes(), content: ActivityContent(state: state, staleDate: nil), pushType: nil)
    }

    /// 보여주거나 기다리는 동안 다른 결제가 왔다면 그 표시는 지우지 않는다. mine 은 show 가 돌려준 번호다.
    static func hide(after seconds: Int, turn mine: Int) async {
        try? await Task.sleep(for: .seconds(seconds))
        if mine == turn { await endAll() }
    }

    static func endAll() async {
        for activity in Activity<PaymentAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    static func notify(_ state: PaymentAttributes.ContentState) async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return false }
        let content = UNMutableNotificationContent()
        content.title = "\(state.title) \(state.amount)"
        content.body = "남은 돈 \(state.remaining)"
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(
                identifier: UUID().uuidString, content: content, trigger: nil))
            return true
        } catch {
            return false
        }
    }
}
