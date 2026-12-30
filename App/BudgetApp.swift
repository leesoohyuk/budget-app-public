import UserNotifications
import LocalAuthentication
import SwiftUI

@main
struct BudgetApp: App {
    private let store = LedgerStore.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(\.locale, Locale(identifier: "ko_KR"))
        }
    }
}

extension LedgerStore {
    static func make() -> LedgerStore {
        #if DEBUG
        // 화면 테스트는 실제 기록과 다른 파일을 쓴다.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-uitest") {
            let url = URL.temporaryDirectory.appendingPathComponent("uitest-ledger.json")
            if arguments.contains("-reset") { try? FileManager.default.removeItem(at: url) }
            let store = LedgerStore(url: url)
            if arguments.contains("-demo") { store.update { $0 = DemoData.make() } }
            if arguments.contains("-notices") { store.update { data in DemoData.notices.forEach { _ = data.receive($0) } } }
            if arguments.contains("-new-app") { store.update { _ = $0.receive("편의점에서 2,300원 결제했어요", app: "com.example.hanbit") } }
            // 결제 알림을 보내는 앱을 흉내 낸다. 단축어 자동화가 이 알림을 받아 가계부에 기록하는지 본다.
            if arguments.contains("-send-notice") {
                Task {
                    let center = UNUserNotificationCenter.current()
                    _ = try? await center.requestAuthorization(options: [.alert, .sound])
                    let content = UNMutableNotificationContent()
                    content.title = "한빛"
                    content.body = "동네책방에서 7,000원 결제했어요"
                    try? await center.add(UNNotificationRequest(
                        identifier: "send-notice", content: content,
                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: 15, repeats: false)))
                }
            }
            // 재부팅 직후처럼 잠금 설정을 앱이 켜진 뒤에야 읽은 경우를 흉내 낸다.
            if arguments.contains("-late-lock") {
                Task {
                    try? await Task.sleep(for: .seconds(4))
                    store.update { $0.settings.lockEnabled = true }
                }
            }
            return store
        }
        #endif
        return LedgerStore()
    }
}

enum AppTab: Hashable { case home, entries, plan, inbox, settings }

struct RootView: View {
    @Environment(LedgerStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    private let lock = LockSession.shared
    @State private var authenticating = false
    @State private var tab = AppTab.home

    private var cover: LockCover {
        guard store.data.settings.lockEnabled else { return .none }
        if !lock.unlocked { return .locked }
        return scenePhase == .active ? .none : .hidden
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("홈", systemImage: "house", value: .home) { HomeView { tab = .inbox } }
            Tab("내역", systemImage: "list.bullet", value: .entries) { EntriesView() }
            Tab("계획", systemImage: "calendar", value: .plan) { PlanView() }
            Tab("확인함", systemImage: "tray", value: .inbox) { InboxView() }
                .badge(store.data.inbox.count)
            Tab("설정", systemImage: "gearshape", value: .settings) { SettingsView() }
        }
        .opacity(cover == .none ? 1 : 0)
        .accessibilityHidden(cover != .none)
        .onChange(of: cover, initial: true) { _, cover in LockWindow.shared.show(cover) { unlock() } }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                store.reloadIfNeeded()
                Task { await ExpiryReminder.schedule() }
                #if DEBUG
                DemoFeed.prepare()
                DemoFeed.watch()
                #endif
                if store.data.settings.lockEnabled && !lock.unlocked { unlock() }
            case .background:
                lock.close()
                #if DEBUG
                DemoFeed.next()
                #endif
            default: break
            }
        }
        .alert("확인해 주세요", isPresented: Binding(
            get: { store.problem != nil }, set: { if !$0 { store.problem = nil } })) {
            Button("확인", role: .cancel) {}
        } message: { Text(store.problem ?? "") }
    }

    private func unlock() {
        guard !authenticating else { return }
        authenticating = true
        let visit = lock.visit
        Task {
            if await AppLock.authenticate() { lock.open(visit) }
            authenticating = false
        }
    }
}

/// 이번에 앱을 연 동안 본인 확인을 마쳤는지. 확인을 마친 곳에서만 연다.
/// 설정값이 바뀐 것을 보고 열면, 기록을 늦게 읽었을 때도 열려 버린다.
@MainActor
@Observable
final class LockSession {
    static let shared = LockSession()
    private(set) var unlocked = false
    /// 앱을 나갈 때마다 바뀐다. 나가기 전에 시작한 확인으로 다시 열리지 않게 한다.
    private(set) var visit = 0

    func open(_ visit: Int) {
        if visit == self.visit { unlocked = true }
    }

    func close() {
        unlocked = false
        visit += 1
    }
}

enum LockCover { case none, hidden, locked }

/// 열려 있는 입력창 위까지 덮도록 별도의 창에 잠금 화면을 띄운다.
@MainActor
final class LockWindow {
    static let shared = LockWindow()
    private var window: UIWindow?

    func show(_ cover: LockCover, unlock: @escaping () -> Void) {
        guard cover != .none else {
            window?.isHidden = true
            window = nil
            return
        }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        let window = window ?? UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: VStack(spacing: 16) {
            Image(systemName: "lock.fill").font(.largeTitle)
            Text("가계부가 잠겨 있습니다")
            if cover == .locked { Button("잠금 풀기", action: unlock).buttonStyle(.borderedProminent) }
        })
        window.isHidden = false
        self.window = window
    }
}

enum AppLock {
    /// Face ID 가 안 되면 아이폰 암호로 풀 수 있다.
    static func authenticate() async -> Bool {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return false }
        return (try? await context.evaluatePolicy(
            .deviceOwnerAuthentication, localizedReason: "가계부를 열려면 확인이 필요합니다.")) ?? false
    }
}
