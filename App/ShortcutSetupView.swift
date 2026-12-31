import SwiftUI

/// 단축어를 받고, 알림을 보내는 앱을 카드·통장에 잇는 화면.
struct ShortcutSetupView: View {
    @Environment(LedgerStore.self) private var store
    @State private var problem = ""

    private let after = [
        "아래에 뜨는 메뉴에서 ‘단축어’를 고릅니다.",
        "단축어 앱에서 ‘단축어 추가’를 누릅니다.",
        "추가된 단축어가 열리면 흐린 글씨 ‘앱’을 눌러 결제 알림을 보내는 앱을 고릅니다. ‘앱’이 안 보이면 오른쪽 위 ‘편집’을 먼저 누릅니다. 옆의 +를 누르면 앱을 더 넣을 수 있습니다.",
        "‘알림을 수신할 때’ 옆의 화살표를 누르고 자동화 토글을 켭니다.",
        "오른쪽 아래 실행(▶)을 한 번 누르고, 위에 가계부의 동작을 실행해도 되는지 묻는 창이 뜨면 ‘허용’을 누릅니다. ‘연결됐습니다’가 나오면 끝입니다. 이때는 가계부에 아무것도 기록하지 않습니다.",
    ]
    private let manual = [
        "단축어 앱에서 +를 누르고 ‘편집’을 누릅니다.",
        "아래의 ‘자동화’를 누르고 ‘알림’을 고릅니다. 흐린 글씨 ‘앱’을 눌러 앱을 고르고, +로 더 넣습니다.",
        "아래 검색칸에서 ‘결제 알림 기록’을 찾아 넣습니다.",
        "‘알림 내용’을 누르고 ‘변수 선택’에서 받은 알림의 제목, 부제목, 본문을 차례로 넣습니다. 사이마다 줄을 바꿉니다.",
        "동작 옆의 화살표를 눌러 ‘보낸 앱’에 받은 알림의 앱을 넣고, 그 앱의 번들 식별자를 고릅니다.",
        "‘알림을 수신할 때’ 옆의 화살표를 눌러 토글이 켜졌는지 보고, 오른쪽 아래 실행(▶)을 한 번 눌러 ‘연결됐습니다’가 나오는지 확인합니다.",
    ]

    var body: some View {
        let linked = Set(store.data.accounts.flatMap { $0.apps ?? [] }).sorted()
        List {
            if !store.data.newApps.isEmpty {
                Section {
                    ForEach(store.data.newApps, id: \.self) { link($0) }
                } header: { Text("어느 카드·통장의 앱인가요?") } footer: {
                    Text("고르면 다음 알림부터 그 카드·통장으로 기록합니다. 이미 기록한 거래는 ‘내역’에서 바꿀 수 있습니다.")
                }
            }
            Section {
                Button { open() } label: {
                    Text("단축어 설정").fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                if !problem.isEmpty { Text(problem).foregroundStyle(.secondary).textSelection(.enabled) }
            }
            Section("누른 다음") { numbered(after) }
            if !linked.isEmpty {
                Section { ForEach(linked, id: \.self) { link($0) } } header: { Text("연결한 앱") } footer: {
                    Text("한 앱에 카드나 통장이 여럿이면 모두 고릅니다. 다른 은행 것도 됩니다. 알림에 적힌 이름이나 끝번호로 구별하고 모르면 확인함에서 물으므로, 카드·통장의 ‘알림 속 다른 이름’에 끝번호를 적어 두세요.")
                }
            }
            Section {
                DisclosureGroup("단축어를 직접 만드는 순서") { numbered(manual) }
            }
            Section("알림이 기록되지 않으면") {
                Text("아이폰 설정 → 알림 → 그 앱에서 알림을 켜고, 미리보기를 ‘항상’이나 ‘잠금 해제 시’로 둡니다.")
                Text("홈 화면에서 그 앱을 길게 눌렀을 때 ‘Face ID 요구 안 함’이 보이면 아이폰의 앱 잠금이 켜진 것입니다. 이때는 알림이 단축어로 오지 않는다고 알려져 있습니다. 은행 앱 자체의 잠금은 괜찮습니다.")
                Text("그래도 안 되면 설정의 ‘자동 기록 점검’에 받은 알림이 있는지 봅니다. 없으면 단축어까지 오지 않은 것입니다.")
            }
        }
        .navigationTitle("단축어 설정")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func numbered(_ steps: [String]) -> some View {
        ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
            Label { Text(step) } icon: { Image(systemName: "\(index + 1).circle.fill") }
        }
    }

    private func link(_ app: String) -> some View {
        let names = store.data.accounts.filter { $0.isLinked(app) }.map(\.name)
        return Menu {
            ForEach(store.data.accounts) { account in
                Toggle(account.name, isOn: Binding(
                    get: { account.isLinked(app) }, set: { _ in store.update { $0.toggle(app: app, account.id) } }))
            }
        } label: {
            HStack {
                Text(app).foregroundStyle(Color.primary)
                Spacer()
                Text(names.isEmpty ? "안 정함" : names.joined(separator: ", ")).foregroundStyle(Color.secondary).multilineTextAlignment(.trailing)
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Color.secondary)
            }
            .contentShape(Rectangle())
        }
    }

    private func open() {
        problem = ""
        do { try ShortcutHandoff.show(ShortcutFile.url()) } catch { problem = error.localizedDescription }
    }
}
