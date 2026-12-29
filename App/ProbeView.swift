import ActivityKit
import SwiftUI
import UserNotifications

/// 자동 기록이 제대로 되는지 점검하는 화면.
struct ProbeView: View {
    @Environment(LedgerStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var records: [ProbeRecord] = []
    @State private var message = ""

    var body: some View {
            List {
                Section("설치 상태") {
                    LabeledContent("위젯과 데이터 공유", value: SharedFolder.url == nil ? "안 됨" : "됨")
                    LabeledContent("다이나믹 아일랜드 허용",
                                   value: ActivityAuthorizationInfo().areActivitiesEnabled ? "켜짐" : "꺼짐")
                    if let date = InstallInfo.current.expiration {
                        LabeledContent("앱 만료") {
                            Text(date, format: .dateTime.month().day().hour().minute())
                        }
                    } else {
                        LabeledContent("앱 만료", value: "정보 없음")
                    }
                }
                Section("시험") {
                    Text("가짜 결제는 아일랜드에만 나오고 가계부에는 기록되지 않습니다.").font(.caption).foregroundStyle(.secondary)
                    Button("가짜 결제 5,500원 보내기") {
                        Task { await sendTest() }
                    }
                    Button("5초 뒤 가짜 결제 80,000원") {
                        Task { await sendLater() }
                    }
                    Text("누른 뒤 바로 홈 화면으로 나가면 돼지 저금통이 움직이는 모습을 볼 수 있습니다.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("다이나믹 아일랜드 지우기") {
                        Task { await PaymentDisplay.endAll() }
                    }
                    Button("알림 허용하기") {
                        Task {
                            let ok = try? await UNUserNotificationCenter.current()
                                .requestAuthorization(options: [.alert, .sound])
                            message = ok == true ? "알림이 허용됐습니다." : "알림이 꺼져 있습니다."
                        }
                    }
                    if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
                }
                Section("받은 알림 \(records.count)개") {
                    ForEach(records) { record in
                        VStack(alignment: .leading, spacing: 4) {
                            Text([record.kind.rawValue, record.amount.map(won)].compactMap { $0 }.joined(separator: " "))
                                .font(.headline)
                            if let note = record.note { Text(note).font(.callout) }
                            Text(record.raw).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                            Text("\(record.date.formatted(date: .abbreviated, time: .standard)) · \(record.wasLocked ? "잠김" : "잠금 풀림") · \(record.display)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Button("받은 알림 목록 지우기", role: .destructive) {
                        do {
                            try ProbeStore.save([])
                            message = ""
                        } catch { message = error.localizedDescription }
                        reload()
                    }
                }
            }
            .navigationTitle("자동 기록 점검")
            .refreshable { reload() }
        .onAppear(perform: reload)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { reload() }
        }
    }

    private func reload() { records = ProbeStore.load() }

    private func sendLater() async {
        // 홈 화면으로 나간 뒤에도 잠깐 더 실행되도록 요청한다.
        let work = UIApplication.shared.beginBackgroundTask()
        defer { UIApplication.shared.endBackgroundTask(work) }
        do {
            try PaymentDisplay.prepare(store.engine.summary(at: Date()))
            message = "5초 뒤에 보냅니다."
            try await Task.sleep(for: .seconds(5))
            await sendTest("시험 마트 80,000원 결제")
        } catch { message = error.localizedDescription }
    }

    private func sendTest(_ text: String = "시험 카드 5,500원 결제") async {
        do {
            try await NoticeRecorder.run(text, pretend: true)
            message = "보냈습니다."
        } catch { message = error.localizedDescription }
        reload()
    }
}
