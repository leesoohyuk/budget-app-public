import Foundation

/// 앱에 들어 있는 서명 정보(프로비저닝 프로파일)에서 필요한 값만 읽는다.
struct InstallInfo {
    var expiration: Date?
    var groups: [String] = []

    static let current: InstallInfo = {
        #if DEBUG
        // 시뮬레이터에는 서명 정보가 없어서 만료가 가까운 모습을 따로 만든다.
        if ProcessInfo.processInfo.arguments.contains("-expiring") {
            return InstallInfo(expiration: Date().addingTimeInterval(40 * 3_600))
        }
        #endif
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return InstallInfo() }
        return parse(data)
    }()

    /// 파일은 서명된 덩어리이고, 그 안에 plist 글이 그대로 들어 있다.
    static func parse(_ data: Data) -> InstallInfo {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                from: Data(data[start.lowerBound..<end.upperBound]), format: nil) as? [String: Any]
        else { return InstallInfo() }
        let entitlements = plist["Entitlements"] as? [String: Any]
        return InstallInfo(
            expiration: plist["ExpirationDate"] as? Date,
            groups: entitlements?["com.apple.security.application-groups"] as? [String] ?? [])
    }
}

/// 앱과 위젯이 함께 쓰는 폴더. 설치 도구가 이름을 바꿀 수 있어서 실행할 때 찾는다.
enum SharedFolder {
    static let baseName = "group.com.mybudget.shared"

    static func candidates(profile: [String], alt: [String]) -> [String] {
        var seen = Set<String>()
        return ((profile + alt).filter { $0.hasPrefix(baseName) } + [baseName])
            .filter { seen.insert($0).inserted }
    }

    static let url: URL? = {
        let alt = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        for name in candidates(profile: InstallInfo.current.groups, alt: alt) {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name) {
                return url
            }
        }
        return nil
    }()
}
