import Foundation
import Observation
import WidgetKit

/// 화면이 함께 보는 가계부. 바뀔 때마다 바로 파일에 저장한다.
@MainActor
@Observable
final class LedgerStore {
    /// 화면과 단축어 동작이 같은 가계부를 쓴다.
    static let shared = make()

    private(set) var data = LedgerData.starter()
    var problem: String?
    /// 지금 열려 있는 입력창. 맨 위 창이 문제를 알린다.
    var openSheets: [UUID] = []
    /// 기존 파일을 읽지 못한 동안에는 덮어쓰지 않는다.
    private var canSave = false
    private let url: URL

    init(url: URL? = nil) {
        self.url = url ?? Self.defaultURL
        load()
    }

    static var defaultURL: URL {
        let folder = SharedFolder.url
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return folder.appendingPathComponent(LedgerFile.name)
    }

    var engine: BudgetEngine { BudgetEngine(data: data) }

    func reloadIfNeeded() {
        if !canSave { load() }
    }

    /// 앱을 열면 위젯도 지금 금액으로 맞춘다. 단축어가 뒤에서 기록한 직후에는 위젯이 늦게 바뀔 수 있다.
    func refreshWidgets() { WidgetCenter.shared.reloadAllTimelines() }

    private func load() {
        guard FileManager.default.fileExists(atPath: url.path) else {
            canSave = true
            return
        }
        let raw: Data
        do {
            raw = try Data(contentsOf: url)
        } catch {
            problem = "기록을 열 수 없습니다. 잠금을 푼 뒤 앱을 다시 열어 주세요. (\(error.localizedDescription))"
            return
        }
        do {
            data = try LedgerFile.decode(raw)
            canSave = true
            problem = nil
        } catch {
            // 망가진 파일은 지우지 않고 옆에 남긴 뒤 새로 시작한다.
            let copy = url.deletingLastPathComponent()
                .appendingPathComponent("ledger-broken-\(Int(Date().timeIntervalSince1970)).json")
            do {
                try FileManager.default.copyItem(at: url, to: copy)
                canSave = true
                problem = "저장된 기록을 읽지 못했습니다. 원본은 따로 보관했습니다. 설정에서 백업을 복원해 주세요."
            } catch {
                problem = "저장된 기록을 읽지 못했습니다. 원본 보호를 위해 새 기록을 저장하지 않습니다."
            }
        }
    }

    @discardableResult
    func update(_ change: (inout LedgerData) -> Void) -> Bool {
        guard canSave else {
            problem = "기록을 열지 못한 상태라 저장하지 않았습니다. 앱을 다시 열어 주세요."
            return false
        }
        var next = data
        change(&next)
        do {
            // 다음에 열 수 없는 값이면 파일에 쓰지 않는다.
            try next.validate()
            try LedgerFile.write(next, to: url)
            data = next
            WidgetCenter.shared.reloadAllTimelines()
            return true
        } catch {
            problem = "저장하지 못했습니다. (\(error.localizedDescription))"
            return false
        }
    }

    /// 백업으로 바꾸기 전에 지금 기록을 옆 파일에 남긴다.
    func restore(from raw: Data) throws {
        var next = try LedgerFile.decode(raw)
        // 예전 백업을 복원하다가 앱 잠금이 풀리지 않게 한다.
        if data.settings.lockEnabled { next.settings.lockEnabled = true }
        let copy = url.deletingLastPathComponent().appendingPathComponent("ledger-before-restore.json")
        if canSave { try LedgerFile.write(data, to: copy) }
        try LedgerFile.write(next, to: url)
        data = next
        canSave = true
        problem = nil
        WidgetCenter.shared.reloadAllTimelines()
    }
}
