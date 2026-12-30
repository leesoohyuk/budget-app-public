import XCTest

/// 단축어 앱의 화면 구성을 알아보는 조사용. 앱에는 들어가지 않는다.
final class ExploreShortcuts: XCTestCase {
    private let s = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
    private var step = 0

    private func look(_ name: String) {
        step += 1
        Thread.sleep(forTimeInterval: 4)
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = String(format: "x%02d-%@", step, name); a.lifetime = .keepAlways; add(a)
        print("TREE \(step) \(name)\n\(s.debugDescription)\nTREEEND")
    }

    private func tap(_ names: [String]) -> Bool {
        for name in names {
            for q in [s.buttons, s.cells, s.staticTexts, s.otherElements, s.images] {
                let e = q.matching(NSPredicate(format: "label ==[c] %@ OR identifier ==[c] %@", name, name)).firstMatch
                if e.waitForExistence(timeout: 2), e.isHittable { e.tap(); print("RESULT 누름 \(name)"); return true }
            }
        }
        print("RESULT 못 찾음 \(names)")
        return false
    }

    func testExplore() {
        continueAfterFailure = true
        let app = XCUIApplication(); app.launchArguments = ["-uitest", "-reset", "-demo"]; app.launch()
        Thread.sleep(forTimeInterval: 8)
        s.launchArguments = ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        s.launch(); look("start")
        for _ in 0..<3 where tap(["계속", "Continue"]) { look("welcome") }
        _ = tap(["단축어 생성", "새로운 단축어", "생성", "추가", "Create Shortcut", "New Shortcut", "Add"]); look("new")
        _ = tap(["편집", "Edit"]); look("edit")
        _ = tap(["자동화", "Automation"]); look("automation")
        let found = s.searchFields.firstMatch
        if found.exists { found.tap(); found.typeText("알림") ; look("search") }
        _ = tap(["알림", "Notification", "Notifications", "알림 받음"]); look("notification")
        _ = tap(["앱", "App", "선택", "Choose"]); look("apps")
    }
}
