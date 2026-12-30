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

    func testExplore() {
        continueAfterFailure = true
        let app = XCUIApplication(); app.launchArguments = ["-uitest", "-reset", "-demo"]; app.launch()
        Thread.sleep(forTimeInterval: 8)
        s.launchArguments = ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        s.launch(); look("start")
        for _ in 0..<3 where tap(["계속", "Continue"]) { look("welcome") }
        _ = tap(["단축어 생성", "새로운 단축어", "생성", "추가", "Create Shortcut", "New Shortcut", "Add"]); look("new")
        _ = tap(["편집기", "편집", "Edit"]); look("edit")
        _ = tap(["자동화"]); look("automation")
        if !tap(["알림"]) { s.swipeUp(); look("automation2"); _ = tap(["알림"]) }
        look("notification")
        if !tap(["앱"]) { _ = tap(["선택", "모든 앱"]) }
        look("apps")
        _ = tap(["건강", "메시지", "캘린더"]); _ = tap(["미리 알림", "사진", "지도"]); look("apps-picked")
        _ = tap(["완료", "확인", "다음", "추가"]); look("after")
        find("결제"); _ = tap(["Continue", "계속"]); look("action-search")
        _ = tap(["결제 알림 기록"]); look("action-added")
        _ = tap(["알림 내용"]); look("text-field")
        _ = tap(["알림", "단축어 입력", "변수 선택"]); look("variable")
        _ = tap(["정보"]); look("info")
        _ = tap(["개인정보 보호"]); look("privacy")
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
