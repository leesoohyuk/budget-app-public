import UIKit

/// 가계부가 만들어 주는 단축어. "알림이 오면 가계부에 기록하기"와 알림 자동화가 함께 들어 있다.
enum ShortcutFile {
    static let name = "결제 알림 기록"
    /// 내용을 바꾸면 올린다. 전에 서명받아 둔 파일을 다시 쓰지 않게 한다.
    static let version = 1
    private static let trigger = "WFNotificationTrigger"

    /// 서명하기 전의 내용. 단축어는 동작을 앱 ID로 찾으므로 이 아이폰에 설치된 앱의 ID를 넣는다.
    static func plist(app: String) throws -> Data {
        let intent = "RecordPaymentIntent"
        let action: [String: Any] = [
            "WFWorkflowActionIdentifier": "\(app).\(intent)",
            "WFWorkflowActionParameters": [
                "UUID": "6B0C5B0E-3C55-4C0B-9D43-7B1F0E6A2C01",
                "AppIntentDescriptor": [
                    "TeamIdentifier": "0000000000", "BundleIdentifier": app, "Name": "가계부", "AppIntentIdentifier": intent],
                "text": notice([["Title"], ["Subtitle"], ["Body"]]),
                "app": notice([["App", "Bundle Identifier"]]),
            ] as [String: Any],
        ]
        let root: [String: Any] = [
            "WFWorkflowActions": [action],
            // 앱은 비워 둔다. 어느 앱의 알림인지는 받은 사람이 단축어 앱에서 고른다.
            "WFWorkflowTriggers": [[
                "WFTriggerIdentifier": trigger, "WFTriggerUUID": "6B0C5B0E-3C55-4C0B-9D43-7B1F0E6A2C02",
                "WFTriggerSerializedParameters": ["SelectedApps": [String]()]] as [String: Any]],
            "WFWorkflowClientVersion": "5114.0.8.3",
            "WFWorkflowMinimumClientVersion": 900, "WFWorkflowMinimumClientVersionString": "900",
            "WFWorkflowIcon": ["WFWorkflowIconGlyphNumber": 59511, "WFWorkflowIconStartColor": 4_282_601_983],
            "WFWorkflowTypes": [String](), "WFQuickActionSurfaces": [String](), "WFWorkflowImportQuestions": [String](),
            "WFWorkflowInputContentItemClasses": ["WFStringContentItem"], "WFWorkflowOutputContentItemClasses": [String](),
            "WFWorkflowHasShortcutInputVariables": false, "WFWorkflowHasOutputFallback": false,
        ]
        return try PropertyListSerialization.data(fromPropertyList: root, format: .xml, options: 0)
    }

    /// 받은 알림의 값들을 한 줄에 하나씩 넣은 글. 그림 글자(U+FFFC) 자리에 값이 들어간다.
    private static func notice(_ paths: [[String]]) -> [String: Any] {
        var values: [String: Any] = [:]
        for (index, path) in paths.enumerated() {
            values["{\(index * 2), 1}"] = [
                "Type": "TriggerOutput", "TriggerIdentifier": trigger,
                "Aggrandizements": path.map { ["Type": "WFPropertyVariableAggrandizement", "PropertyName": $0] }] as [String: Any]
        }
        return ["WFSerializationType": "WFTextTokenString", "Value": [
            "string": paths.map { _ in "\u{FFFC}" }.joined(separator: "\n"), "attachmentsByRange": values] as [String: Any]]
    }
}

enum ShortcutFileError: LocalizedError {
    case offline, refused, noMenu
    var errorDescription: String? {
        switch self {
        case .offline: "인터넷에 연결하지 못했습니다. 연결을 확인하고 다시 눌러 주세요."
        case .refused: "서명 서비스가 단축어를 만들어 주지 못했습니다. 잠시 뒤 다시 눌러 주세요. 계속 안 되면 아래 순서대로 직접 만들 수 있습니다."
        case .noMenu: "단축어 앱을 찾지 못했습니다. 지워졌다면 App Store에서 다시 받아 주세요."
        }
    }
}

/// 아이폰은 서명된 단축어만 받는다. 서명은 맥에서만 할 수 있어 HubSign에 맡기고, 받은 파일은 다시 쓴다.
/// 보내는 것은 위의 단축어 내용뿐이고 거래나 금액은 없다.
enum ShortcutSigner {
    private static let service = URL(string: "https://hubsign.routinehub.services/sign")!

    static func file() async throws -> URL {
        let app = Bundle.main.bundleIdentifier ?? ""
        let folder = URL.applicationSupportDirectory.appending(path: "Shortcut/\(ShortcutFile.version)-\(app)")
        let file = folder.appending(path: "\(ShortcutFile.name).shortcut")
        if let saved = try? Data(contentsOf: file), isSigned(saved) { return file }

        let boundary = "budget-\(UUID().uuidString)"
        var request = URLRequest(url: service, timeoutInterval: 40)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let body = form(try ShortcutFile.plist(app: app), boundary: boundary)
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession(configuration: .ephemeral).upload(for: request, from: body)
        } catch { throw ShortcutFileError.offline }
        guard (response as? HTTPURLResponse)?.statusCode == 200, isSigned(data) else { throw ShortcutFileError.refused }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        return file
    }

    /// 애플의 서명된 파일은 AEA1로 시작한다. 안내 페이지 같은 다른 답을 걸러낸다.
    static func isSigned(_ data: Data) -> Bool { data.count < 1_000_000 && data.starts(with: Data("AEA1".utf8)) }

    static func form(_ plist: Data, boundary: String) -> Data {
        Data("""
        --\(boundary)\r
        Content-Disposition: form-data; name="shortcutName"\r
        \r
        Budget\r
        --\(boundary)\r
        Content-Disposition: form-data; name="shortcut"; filename="budget.shortcut"\r
        Content-Type: application/octet-stream\r
        \r

        """.utf8) + plist + Data("\r\n--\(boundary)--\r\n".utf8)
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
