import UIKit

/// 가계부가 건네주는 단축어. "알림이 오면 가계부에 기록하기"와 알림 자동화가 함께 들어 있다.
/// 아이폰은 서명된 단축어만 받으므로 tools/make_shortcut.py로 미리 서명받아 앱에 넣어 둔다.
enum ShortcutFile {
    static let name = "결제 알림 기록"

    /// 단축어는 동작을 앱 ID로 찾는다. 설치할 때 ID가 바뀌면 그 ID로 만든 파일이 있어야 한다.
    static func url(app: String = Bundle.main.bundleIdentifier ?? "") throws -> URL {
        guard let source = Bundle.main.url(forResource: "record-\(app)", withExtension: "shortcut") else {
            throw ShortcutFileError.missing(app)
        }
        let source = ProcessInfo.processInfo.environment["PROBE"].map { URL(filePath: $0) } ?? source
        // 단축어 앱은 파일 이름을 단축어 이름으로 쓴다.
        let file = URL.temporaryDirectory.appending(path: "\(name).shortcut")
        try Data(contentsOf: source).write(to: file, options: .atomic)
        return file
    }
}

enum ShortcutFileError: LocalizedError {
    case missing(String), noMenu
    var errorDescription: String? {
        switch self {
        case .missing(let app): "이 앱의 ID로 만든 단축어가 아직 들어 있지 않습니다. 앱 ID: \(app)"
        case .noMenu: "단축어 앱을 찾지 못했습니다. 지워졌다면 App Store에서 다시 받아 주세요."
        }
    }
}

/// 파일을 넘길 앱을 고르는 아이폰 메뉴. 다른 앱이 단축어 파일을 바로 열게 하는 길은 이것뿐이다.
@MainActor
final class ShortcutHandoff: NSObject, UIDocumentInteractionControllerDelegate {
    /// 메뉴가 떠 있는 동안 붙들고 있어야 사라지지 않는다.
    private static var current: ShortcutHandoff?
    private let menu: UIDocumentInteractionController

    private init(_ file: URL) {
        menu = UIDocumentInteractionController(url: file)
        super.init()
        menu.delegate = self
    }

    static func show(_ file: URL) throws {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        var top = window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        guard let view = top?.view else { throw ShortcutFileError.noMenu }
        let handoff = ShortcutHandoff(file)
        current = handoff
        let bottom = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 1, width: 1, height: 1)
        guard handoff.menu.presentOpenInMenu(from: bottom, in: view, animated: true) else { throw ShortcutFileError.noMenu }
    }
}
