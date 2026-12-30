import SwiftUI

/// 단축어를 받는 주소. 애플의 단축어 공유 주소만 받는다.
enum ShortcutLink {
    static let key = "shortcutLink"

    /// 올바른 주소를 열면 단축어 앱이 "이 단축어를 추가할까요?"라고 묻는다.
    static func url(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme == "https",
              ["www.icloud.com", "icloud.com"].contains(url.host() ?? ""), url.user() == nil, url.port == nil else { return nil }
        let parts = url.path().split(separator: "/")
        guard parts.count == 2, parts[0] == "shortcuts", parts[1].count >= 32,
              parts[1].allSatisfy({ $0.isHexDigit || $0 == "-" }) else { return nil }
        return URL(string: "https://www.icloud.com/shortcuts/\(parts[1])")
    }
}

/// 단축어를 받고, 알림을 보내는 앱을 카드·통장에 잇는 화면.
struct ShortcutSetupView: View {
    @Environment(LedgerStore.self) private var store
    @Environment(\.openURL) private var openURL
    @AppStorage(ShortcutLink.key) private var link = ""
    @State private var problem = ""

    private let after = [
        "단축어 앱이 열리면 ‘단축어 추가’를 누릅니다.",
        "추가한 단축어의 편집 화면에서 ‘자동화’를 켭니다.",
        "알림을 받을 앱을 모두 고릅니다. 앱이 여러 개여도 단축어는 하나면 됩니다.",
    ]
    private let manual = [
        "단축어 앱에서 +를 눌러 새 단축어를 만들고, ‘결제 알림 기록’ 동작을 찾아 넣습니다.",
        "편집 화면에서 ‘자동화’를 누르고 ‘알림’을 고른 뒤, 결제 알림을 보내는 앱을 모두 고릅니다.",
        "‘알림 내용’ 칸에 받은 알림의 제목, 부제목, 본문을 차례로 넣고 사이마다 줄을 바꿉니다.",
        "‘보낸 앱’ 칸에 받은 알림의 앱을 넣고, 그 앱의 ‘번들 식별자’를 고릅니다.",
        "‘실행 전에 확인’은 끄고, 정보 버튼의 개인정보 보호에서 ‘잠겨 있을 때 실행 허용’을 켭니다.",
    ]

    var body: some View {
        let linked = store.data.accounts.flatMap { account in (account.apps ?? []).map { (app: $0, account: account) } }
        List {
            Section {
                Button { open() } label: {
                    Label("단축어 설정", systemImage: "square.and.arrow.down").fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                if !problem.isEmpty { Text(problem).foregroundStyle(.secondary) }
            }
            if ShortcutLink.url(link) != nil { Section("누른 다음") { numbered(after) } }
            if !store.data.newApps.isEmpty {
                Section {
                    ForEach(store.data.newApps, id: \.self) { picker($0, nil) }
                } header: { Text("어느 카드·통장의 앱인가요?") } footer: {
                    Text("고르면 다음 알림부터 그 카드·통장으로 기록합니다. 이미 기록한 거래는 ‘내역’에서 바꿀 수 있습니다.")
                }
            }
            if !linked.isEmpty {
                Section("연결한 앱") { ForEach(linked, id: \.app) { picker($0.app, $0.account.id) } }
            }
            Section {
                DisclosureGroup("단축어를 직접 만드는 순서") { numbered(manual) }
                DisclosureGroup("단축어 주소 바꾸기") {
                    TextField("https://www.icloud.com/shortcuts/…", text: $link)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("shortcutLink")
                    if !link.isEmpty, ShortcutLink.url(link) == nil {
                        Text("단축어 앱에서 복사한 iCloud 링크가 아닙니다.").foregroundStyle(.red)
                    }
                }
            } footer: {
                Text("직접 만든 단축어를 공유 → ‘iCloud 링크 복사’로 복사해 여기에 넣으면, 다음부터 위의 버튼으로 바로 받을 수 있습니다.")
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

    private func picker(_ app: String, _ id: UUID?) -> some View {
        Picker(app, selection: Binding(get: { id }, set: { id in store.update { $0.link(app: app, to: id) } })) {
            Text("안 정함").tag(UUID?.none)
            ForEach(store.data.accounts) { Text($0.name).tag(UUID?.some($0.id)) }
        }
    }

    private func open() {
        let saved = ShortcutLink.url(link)
        guard let url = saved ?? URL(string: "shortcuts://create-shortcut") else { return }
        openURL(url) { ok in
            problem = !ok ? "단축어 앱을 열지 못했습니다. 단축어 앱이 지워졌다면 App Store에서 다시 받아 주세요."
                : saved == nil ? "아직 받을 단축어가 없어 새로 만드는 화면을 열었습니다. 아래 순서대로 만들어 주세요." : ""
        }
    }
}
