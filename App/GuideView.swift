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
