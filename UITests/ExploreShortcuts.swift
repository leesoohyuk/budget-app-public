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
                let e = q.matching(NSPredicate(format: "label ==[c] %@ OR identifier ==[c] %@ OR label BEGINSWITH %@", name, name, name + ",")).firstMatch
                if e.waitForExistence(timeout: 2), e.isHittable { e.tap(); print("RESULT 누름 \(name)"); return true }
            }
        }
        print("RESULT 못 찾음 \(names)")
        return false
    }

    /// 단순한 것, 자동화만 있는 것, 우리 것을 차례로 넘겨 어디서 막히는지 가린다.
    func testExplore() {
        continueAfterFailure = true
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "probe")
        for name in ["1-plain", "2-trigger", "3-app"] {
            let app = XCUIApplication()
            app.launchArguments = ["-uitest", "-reset", "-demo", "-new-app", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
            app.launchEnvironment["PROBE"] = root.appending(path: name + ".shortcut").path
            app.launch()
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS '새 앱 1개'")).firstMatch
            guard row.waitForExistence(timeout: 40) else { print("RESULT \(name) 홈 없음"); continue }
            row.tap(); Thread.sleep(forTimeInterval: 2)
            app.buttons.matching(NSPredicate(format: "label == '단축어 설정'")).allElementsBoundByIndex.first { $0.frame.width > 200 }?.tap()
            let target = app.cells.matching(NSPredicate(format: "label IN {'단축어', 'Shortcuts'}")).firstMatch
            guard target.waitForExistence(timeout: 30) else { print("RESULT \(name) 메뉴 없음"); continue }
            Thread.sleep(forTimeInterval: 3); target.tap()
            for index in 0..<5 {
                Thread.sleep(forTimeInterval: 6)
                let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                a.name = "\(name)-\(index)"; a.lifetime = .keepAlways; add(a)
                print("RESULT \(name) \(index) 단축어 \(s.state.rawValue) 가계부 \(app.state.rawValue)")
                let host = s.state == .runningForeground ? s : app
                let go = host.buttons.matching(NSPredicate(format: "label IN {'계속', 'Continue', '단축어 추가', 'Add Shortcut'}")).firstMatch
                if go.exists { print("RESULT \(name) 누름 \(go.label)"); go.tap() }
            }
            print("TREE \(name)\n\((s.state == .runningForeground ? s : app).debugDescription)\nTREEEND")
        }
    }

    /// 아래 서랍의 검색칸을 연다.
    private func find(_ text: String) {
        let field = s.searchFields.firstMatch
        guard field.waitForExistence(timeout: 5) else { print("RESULT 검색칸 없음"); return }
        if !field.isHittable { s.swipeUp(); Thread.sleep(forTimeInterval: 1) }
        guard field.isHittable else { print("RESULT 검색칸이 가려짐"); return }
        field.tap(); if !text.isEmpty { field.typeText(text) }
    }
}
