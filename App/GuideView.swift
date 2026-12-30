import SwiftUI
import UserNotifications

/// 앱이 언제까지 열리는지와 만료 알림.
struct InstallSection: View {
    @State private var next: Date?
    @State private var message = ""

    var body: some View {
        Section {
            if let expiration = InstallInfo.current.expiration {
                LabeledContent("앱 만료", value: ExpiryReminder.text(expiration)).task { await refresh() }
                if let next {
                    LabeledContent("다음 알림", value: ExpiryReminder.text(next))
                } else if !ExpiryReminder.plans(expiration: expiration, now: Date()).isEmpty {
                    Button("만료 알림 켜기") { Task { await allow() } }
                }
            } else {
                LabeledContent("앱 만료", value: "정보 없음")
            }
            if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
        } header: { Text("설치") } footer: {
            Text("PC가 켜져 있고 같은 Wi-Fi에 있으면 자동으로 갱신됩니다. 안 됐을 때를 대비해 만료 이틀 전과 하루 전에 알려 줍니다.")
        }
    }

    @discardableResult
    private func refresh() async -> String? {
        let result = await ExpiryReminder.schedule()
        next = result.next
        return result.problem
    }

    private func allow() async {
        let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        message = ok ? "알림을 예약하는 중입니다." : "아이폰의 설정 → 알림 → 가계부에서 알림을 허용해 주세요."
        // 아이폰이 아예 답하지 않으면 아래에서 계속 기다리게 되므로, 그때도 결과를 알려 준다.
        let deadline = Task {
            try await Task.sleep(for: .seconds(75))
            if next == nil { message = "아이폰이 답하지 않아 알림을 예약하지 못했습니다. 앱을 껐다 켜고 다시 눌러 주세요." }
        }
        defer { deadline.cancel() }
        var problem = await refresh()
        // 허용한 직후에는 아직 반영되지 않아 예약이 거절될 수 있다. 바쁜 기기에서는 수십 초가 걸린다.
        for _ in 0..<60 where ok && next == nil {
            try? await Task.sleep(for: .seconds(1))
            problem = await refresh()
        }
        guard ok else { return }
        message = next != nil ? "" : "알림을 예약하지 못했습니다. 앱을 껐다 켜고 다시 눌러 주세요." + (problem.map { " (\($0))" } ?? "")
    }
}

/// 단축어 자동화를 만드는 순서.
struct GuideView: View {
    @Environment(LedgerStore.self) private var store

    private let steps = [
        "설정의 ‘카드·통장’에서 이름을 쓰는 은행과 상품권 이름으로 바꿉니다. 이것은 한 번만 하면 됩니다.",
        "단축어 앱에서 +를 눌러 새 단축어를 만들고, ‘결제 알림 기록’ 동작을 찾아 넣습니다.",
        "편집 화면에서 ‘자동화’를 누르고 ‘알림’을 고른 뒤, 결제 알림을 보내는 앱 하나를 고릅니다.",
        "‘알림 내용’ 칸에 받은 알림의 제목, 부제목, 본문을 차례로 넣고 사이마다 줄을 바꿉니다.",
        "‘카드·통장’ 칸에서 그 앱의 이름을 고릅니다.",
        "‘실행 전에 확인’은 끄고, 정보 버튼의 개인정보 보호에서 ‘잠겨 있을 때 실행 허용’을 켭니다.",
        "작은 금액을 결제해 내역이나 확인함에 나오는지 봅니다.",
        "잘 되면 단축어를 길게 눌러 복제하고, 앱과 ‘카드·통장’만 바꿔 다음 앱 것을 만듭니다.",
    ]

    var body: some View {
        List {
            Section {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    Label { Text(step) } icon: { Image(systemName: "\(index + 1).circle.fill") }
                }
            } header: { Text("앱마다 한 번씩") } footer: {
                Text("iOS 27부터 됩니다. 아이폰의 메뉴 이름은 조금 다를 수 있습니다. 단축어를 다른 곳에서 받았다면 자동화가 꺼진 채로 들어오니, 편집 화면에서 켜 주세요.")
            }
            Section("만들어야 할 자동화") {
                ForEach(store.data.accounts.filter { $0.name != "현금" }) { Text($0.name) }
            }
            Section("알림이 기록되지 않으면") {
                Text("아이폰 설정 → 알림 → 그 앱에서 알림을 켜고, 미리보기를 ‘항상’이나 ‘잠금 해제 시’로 둡니다.")
                Text("홈 화면에서 그 앱을 길게 눌렀을 때 ‘Face ID 요구 안 함’이 보이면 아이폰의 앱 잠금이 켜진 것입니다. 이때는 알림이 단축어로 오지 않는다고 알려져 있습니다. 은행 앱 자체의 잠금은 괜찮습니다.")
                Text("그래도 안 되면 설정의 ‘자동 기록 점검’에 받은 알림이 있는지 봅니다. 없으면 단축어까지 오지 않은 것입니다.")
            }
        }
        .navigationTitle("자동 기록 켜는 법")
        .navigationBarTitleDisplayMode(.inline)
    }
}
