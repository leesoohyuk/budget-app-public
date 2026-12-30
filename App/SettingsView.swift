import SwiftUI
import UniformTypeIdentifiers

/// 내보낼 파일 하나.
struct ExportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct SettingsView: View {
    @Environment(LedgerStore.self) private var store
    @State private var export: ExportFile?
    @State private var exportType = UTType.json
    @State private var exporting = false
    @State private var importing = false
    @State private var pending: Data?
    @State private var confirmRestore = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                Section("돈 관리") {
                    NavigationLink("카드·통장") { AccountsView() }
                    NavigationLink("예외 규칙") { RulesView() }
                    Picker("한 달의 시작일", selection: Binding(
                        get: { store.data.settings.monthStartDay },
                        set: { day in store.update { $0.settings.monthStartDay = day } })) {
                        ForEach(1...31, id: \.self) { Text("\($0)일").tag($0) }
                    }
                }
                Section {
                    Button("백업 파일 만들기", systemImage: "square.and.arrow.up") { startExport(.json) }
                    Button { startImport() } label: {
                        Label("백업에서 복원", systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity, alignment: .leading)
                    }
                        .ask("지금 기록을 백업으로 바꿀까요?", detail: "지금 있는 거래와 설정이 모두 백업 내용으로 바뀝니다.",
                             confirm: "바꾸기", isPresented: $confirmRestore) { restore() }
                    Button("엑셀용 CSV 내보내기", systemImage: "tablecells") { startExport(.commaSeparatedText) }
                } header: { Text("백업") } footer: {
                    Text("파일에는 모든 거래가 암호화되지 않은 채 들어 있습니다. 안전한 곳에 보관하세요.")
                }
                Section("보안") {
                    Toggle("앱 잠금 (Face ID)", isOn: Binding(
                        get: { store.data.settings.lockEnabled }, set: { setLock($0) }))
                }
                Section("자동 기록") {
                    NavigationLink { ShortcutSetupView() } label: {
                        // 빈 값을 넣은 LabeledContent는 이름까지 읽히지 않아, 값이 있을 때만 붙인다.
                        HStack {
                            Text("단축어 설정")
                            Spacer()
                            if !store.data.newApps.isEmpty { Text("새 앱 \(store.data.newApps.count)개").foregroundStyle(.secondary) }
                        }
                    }
                    NavigationLink("자동 기록 점검") { ProbeView() }
                }
                InstallSection()
            }
            .navigationTitle("설정")
            .fileExporter(isPresented: $exporting, document: export, contentType: exportType,
                          defaultFilename: "가계부-\(fileDate)") { result in
                if case .failure(let error) = result { message = "내보내지 못했습니다. (\(error.localizedDescription))" }
                export = nil
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                do {
                    let url = try result.get()
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let raw = try Data(contentsOf: url)
                    _ = try LedgerFile.decode(raw)
                    pending = raw
                    // 파일 고르는 창이 다 닫힌 뒤에 묻는다. 닫히는 중에는 새 창이 뜨지 않을 수 있다.
                    Task {
                        try? await Task.sleep(for: .milliseconds(700))
                        confirmRestore = true
                    }
                } catch { message = "가계부 백업 파일로 읽을 수 없습니다. (\(error.localizedDescription))" }
            }
            .alert("알림", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("확인", role: .cancel) {}
            } message: { Text(message ?? "") }
        }
    }

    private var fileDate: String { Date().formatted(.iso8601.year().month().day()) }

    private func restore() {
        guard let raw = pending else { return }
        pending = nil
        do {
            // 이미 앱을 열어 쓰는 중이므로, 백업에 잠금이 켜져 있어도 다시 묻지 않는다.
            LockSession.shared.open(LockSession.shared.visit)
            try store.restore(from: raw)
            message = "복원했습니다. 거래 \(store.data.entries.count)개가 있습니다."
        } catch { message = "복원하지 못했습니다. 지금 기록은 그대로입니다. (\(error.localizedDescription))" }
    }

    private func startImport() {
#if DEBUG
        // 화면 테스트는 파일 고르기를 건너뛰고 확인 창만 본다.
        if ProcessInfo.processInfo.arguments.contains("-restore") {
            pending = try? LedgerFile.encode(store.data)
            confirmRestore = true
            return
        }
#endif
        importing = true
    }

    private func startExport(_ type: UTType) {
        do {
            export = ExportFile(data: type == .json ? try LedgerFile.encode(store.data) : LedgerFile.csv(store.data))
            exportType = type
            exporting = true
        } catch { message = "파일을 만들지 못했습니다. (\(error.localizedDescription))" }
    }

    /// 켤 때도 끌 때도 본인인지 확인한다. 확인할 수 없으면 켜지지 않아 갇히지 않는다.
    private func setLock(_ on: Bool) {
        let lock = LockSession.shared, visit = lock.visit
        Task {
            if await AppLock.authenticate() {
                // 방금 확인했으므로 켠 직후에는 다시 묻지 않는다.
                lock.open(visit)
                store.update { $0.settings.lockEnabled = on }
            } else {
                message = "본인 확인을 하지 못해 바꾸지 않았습니다. 아이폰에 암호가 설정돼 있는지 확인해 주세요."
            }
        }
    }
}

struct AccountsView: View {
    @Environment(LedgerStore.self) private var store
    @State private var editing: Account?

    var body: some View {
        List {
            ForEach(store.data.accounts) { account in
                Button { editing = account } label: {
                    HStack {
                        Text(account.name)
                        Spacer()
                        if account.isPrepaid {
                            Text("잔액 " + won(store.data.voucherBalance(account.id).face)).foregroundStyle(.secondary)
                        }
                    }
                }
                .foregroundStyle(.primary)
            }
            Button("카드·통장 추가", systemImage: "plus") { editing = Account(name: "") }
        }
        .navigationTitle("카드·통장")
        .safeAreaInset(edge: .bottom) {
            Text("쓰는 은행과 상품권 이름으로 바꾸면 알림에서 알아봅니다. 이름은 이 아이폰에만 저장됩니다.")
                .font(.footnote).foregroundStyle(.secondary).padding()
        }
        .sheet(item: $editing) { AccountEditor(account: $0) }
    }
}

struct AccountEditor: View {
    @Environment(LedgerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var account: Account
    @State private var actual = 0
    @State private var confirmDelete = false

    var body: some View {
        let isNew = store.data.account(account.id) == nil
        let balance = store.data.voucherBalance(account.id)
        NavigationStack {
            Form {
                Section {
                    TextField("이름", text: $account.name)
                    LabeledContent("알림 속 다른 이름") {
                        TextField("쉼표로 구분", text: Binding(
                            get: { account.keywords ?? "" }, set: { account.keywords = $0.isEmpty ? nil : $0 }))
                            .multilineTextAlignment(.trailing)
                    }
                    Picker("종류", selection: $account.role) {
                        Text("카드·통장").tag(AccountRole?.none)
                        Text("충전식 상품권").tag(AccountRole?.some(.prepaid))
                        Text("애플 지갑").tag(AccountRole?.some(.wallet))
                    }
                    if account.isPrepaid {
                        Stepper("충전 할인 \(account.discount ?? 0)%", value: Binding(
                            get: { account.discount ?? 0 }, set: { account.discount = $0 }), in: 0...50)
                    }
                } footer: {
                    if account.isPrepaid {
                        Text("100,000원을 충전하면 \(won(account.price(of: 100_000)))이 나가는 것으로 계산합니다. 통장 출금 알림이 오면 실제 금액으로 맞춥니다.")
                    } else if account.role == .wallet {
                        Text("지갑과 카드 앱이 같은 결제를 알리면 하나로 합칩니다.")
                    }
                }
                if !isNew, store.data.prepaid(account.id) != nil {
                    Section {
                        MoneyRow(title: "가계부의 잔액", amount: balance.face)
                        HStack {
                            Text("실제 잔액")
                            AmountField(value: $actual, id: "actual", label: "실제 잔액")
                        }
                        if actual < balance.face {
                            Button("\(won(balance.face - actual)) 쓴 것으로 기록") { fix(.spent) }
                        } else if actual > balance.face {
                            Button("\(won(actual - balance.face)) 충전한 것으로 기록") { fix(.charged) }
                            Button("\(won(actual - balance.face)) 적립·환급으로 기록") { fix(.bonus) }
                        }
                    } header: { Text("잔액 맞추기") } footer: {
                        Text("상품권 앱에 보이는 잔액을 넣으면, 알림이 오지 않은 결제나 충전을 차이만큼 기록합니다.")
                    }
                }
                if !isNew {
                    Section {
                        DeleteRow("지우기") { confirmDelete = true }
                            .ask("이 카드·통장을 지울까요?", detail: "이 카드·통장의 예외 규칙도 지워지고, 거래는 남습니다.", isPresented: $confirmDelete) {
                                if store.update({ $0.removeAccount(account.id) }) { dismiss() }
                            }
                    }
                }
            }
            .editorSheet(changed: isNew ? !account.name.isEmpty : store.data.account(account.id) != account)
            .navigationTitle(isNew ? "카드·통장 추가" : "카드·통장")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") { save() }
                        .disabled(account.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { actual = max(0, balance.face) }
        }
    }

    private func fix(_ how: VoucherFix) {
        store.update { $0.fixVoucher(account.id, to: actual, as: how) }
    }

    private func save() {
        var saved = account
        saved.name = saved.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !saved.isPrepaid { saved.discount = nil }
        let done = store.update { data in
            if let index = data.accounts.firstIndex(where: { $0.id == saved.id }) {
                data.accounts[index] = saved
            } else {
                data.accounts.append(saved)
            }
        }
        if done { dismiss() }
    }
}

struct RuleDraft: Identifiable {
    var rule: ExclusionRule?
    let id = UUID()
}

struct RulesView: View {
    @Environment(LedgerStore.self) private var store
    @State private var draft: RuleDraft?

    var body: some View {
        List {
            Section {
                ForEach(store.data.rules) { rule in
                    Button { draft = RuleDraft(rule: rule) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(condition(rule))
                            Text(rule.action.title).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(.primary)
                }
                .onDelete { offsets in store.update { $0.rules.remove(atOffsets: offsets) } }
                Button("규칙 추가", systemImage: "plus") { draft = RuleDraft(rule: nil) }
            } footer: {
                Text("규칙에 맞는 거래는 수입·지출 합계에서 빠집니다. 위에 있는 규칙을 먼저 적용합니다.")
            }
        }
        .navigationTitle("예외 규칙")
        .sheet(item: $draft) { RuleEditor(draft: $0) }
    }

    private func condition(_ rule: ExclusionRule) -> String {
        let account = store.data.accounts.first { $0.id == rule.accountID }?.name
        let keyword = rule.trimmedKeyword.isEmpty ? nil : "‘\(rule.trimmedKeyword)’ 포함"
        return [account, keyword, rule.direction.title].compactMap { $0 }.joined(separator: " · ")
    }
}

struct RuleEditor: View {
    @Environment(LedgerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var rule: ExclusionRule

    init(draft: RuleDraft) { _rule = State(initialValue: draft.rule ?? ExclusionRule()) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("카드·통장", selection: $rule.accountID) {
                        Text("모두").tag(UUID?.none)
                        ForEach(store.data.accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    Picker("방향", selection: $rule.direction) {
                        ForEach(RuleDirection.allCases) { Text($0.title).tag($0) }
                    }
                    TextField("상대방이나 단어 (비워도 됨)", text: $rule.keyword)
                } header: { Text("어떤 거래를") } footer: {
                    if !rule.isValid { Text("카드·통장이나 단어 중 하나는 정해야 합니다.") }
                }
                Section("어떻게") {
                    Picker("처리", selection: $rule.action) {
                        ForEach(RuleAction.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline).labelsHidden()
                }
            }
            .editorSheet(changed: rule.isValid && !store.data.rules.contains(rule))
            .navigationTitle("예외 규칙")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        store.update { data in
                            if let index = data.rules.firstIndex(where: { $0.id == rule.id }) {
                                data.rules[index] = rule
                            } else {
                                data.rules.append(rule)
                            }
                        }
                        if store.problem == nil { dismiss() }
                    }
                    .disabled(!rule.isValid)
                }
            }
        }
    }
}
