import XCTest

/// QA 공통 도구. 테스트마다 고유한 이름으로 데이터를 만들어 앞 테스트에 기대지 않는다.
class QABase: XCTestCase {
    var app: XCUIApplication!
    var lang = "ko"

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    func launch() {
        app.launchArguments = lang == "en"
            ? ["-AppleLanguages", "(en-US)", "-AppleLocale", "en_US"]
            : ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        sleep(2)
        dismissPopups()
    }

    /// 강제로 끄고 다시 켠다.
    func relaunch() {
        app.terminate()
        sleep(1)
        launch()
    }

    /// 만족도 · 함께 쓰기 좋은 앱 같은 저절로 뜨는 창을 닫는다(검사 대상은 따로 적는다).
    func dismissPopups() {
        for _ in 0..<3 {
            let pop = app.otherElements["PopoverDismissRegion"]
            if pop.exists { pop.tap(); sleep(1); continue }
            if app.alerts.count > 0 {
                let a = app.alerts.firstMatch
                let close = a.buttons.element(boundBy: a.buttons.count - 1)
                if close.exists { close.tap(); sleep(1); continue }
            }
            break
        }
    }

    /// 온보딩이 떠 있으면 건너뛴다.
    func skipOnboardingIfNeeded() {
        let skip = app.navigationBars.buttons.element(boundBy: 0)
        if app.buttons[lang == "en" ? "Get Started" : "시작하기"].exists || app.buttons[lang == "en" ? "Skip" : "건너뛰기"].exists {
            if skip.exists { skip.tap(); sleep(1) }
        }
        dismissPopups()
        ensureDemoOff()
    }

    /// 앞 테스트가 데모를 켠 채 끝났으면 끈다(맨 위 띠의 켜진 스위치).
    func ensureDemoOff() {
        let on = app.switches.allElementsBoundByIndex.first { $0.frame.minY < 140 && ($0.value as? String) == "1" && $0.isHittable }
        if let on { on.tap(); sleep(2) }
    }

    func tab(_ i: Int) {
        let b = app.tabBars.buttons.element(boundBy: i)
        XCTAssertTrue(b.waitForExistence(timeout: 10), "탭 \(i) 없음")
        b.tap()
        sleep(1)
        dismissPopups()
    }

    func field(placeholderBeginsWith p: String) -> XCUIElement {
        app.textFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH %@", p)).firstMatch
    }

    func replaceText(_ f: XCUIElement, _ text: String) {
        XCTAssertTrue(f.waitForExistence(timeout: 5), "입력칸 없음")
        sleep(1) // 시트가 다 뜰 때까지
        // 키보드에 가려 있으면 위로 끌어 올린다
        for _ in 0..<4 {
            let kb = app.keyboards.firstMatch
            guard kb.exists, f.frame.maxY > kb.frame.minY - 8 else { break }
            let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            top.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
            sleep(1)
        }
        let focused = NSPredicate(format: "hasKeyboardFocus == true")
        f.tap()
        for _ in 0..<3 {
            if (f.value(forKey: "hasKeyboardFocus") as? Bool) == true { break }
            f.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
            if (f.value(forKey: "hasKeyboardFocus") as? Bool) == true { break }
            _ = XCTWaiter.wait(for: [expectation(for: focused, evaluatedWith: f)], timeout: 1.5)
            if (f.value(forKey: "hasKeyboardFocus") as? Bool) == true { break }
        }
        // 커서를 글 끝으로(누른 자리에 커서가 놓이므로)
        if (f.value(forKey: "hasKeyboardFocus") as? Bool) == true {
            f.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
            usleep(300_000)
        }
        // 앱이 글자마다 쉼표를 다시 넣으므로 한 글자씩 지운다
        for _ in 0..<40 {
            let v = (f.value as? String) ?? ""
            if v.isEmpty || v == f.placeholderValue && !(f.value(forKey: "hasKeyboardFocus") as? Bool ?? false) { break }
            if v == f.placeholderValue, (f.placeholderValue ?? "").isEmpty == false {
                // 값이 안내 글자와 같으면 실제 값인지 모르니 한 번 지워 본다
                f.typeText(XCUIKeyboardKey.delete.rawValue)
                if (f.value as? String) == v { break }
                continue
            }
            f.typeText(XCUIKeyboardKey.delete.rawValue)
        }
        // 사람 속도로 한 글자씩 친다
        for ch in text { f.typeText(String(ch)); usleep(250_000) }
    }

    func anyElement(labelContains s: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch
    }

    /// 위로 쓸어 올리며 찾는다.
    @discardableResult
    func scrollTo(_ e: XCUIElement, max: Int = 8) -> Bool {
        for _ in 0..<max {
            if e.exists && e.isHittable { return true }
            app.swipeUp()
        }
        return e.exists
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// 보이는(누를 수 있는) 첫 버튼
    func hittableButton(_ label: String) -> XCUIElement? {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.first { $0.exists && $0.isHittable }
    }

    /// 목록 줄을 밀어 삭제한다.
    func swipeDelete(_ row: XCUIElement) {
        row.swipeLeft()
        sleep(1)
        let del = hittableButton(lang == "en" ? "Delete" : "삭제")
        XCTAssertNotNil(del, "밀어서 나온 삭제 버튼이 보여야 함")
        del?.tap()
        sleep(1)
        // 확인 창이 뜨면 확정
        let confirm = app.buttons.matching(NSPredicate(format: lang == "en" ? "label CONTAINS[c] 'Delete'" : "label CONTAINS '삭제'"))
            .allElementsBoundByIndex.first { $0.isHittable }
        if let confirm { confirm.tap(); sleep(1) }
    }

    /// 자산 탭 오른쪽 위의 '자산 추가'(목록이 비면 가운데에도 같은 이름 버튼이 생긴다)
    func addAssetButton() -> XCUIElement {
        let q = app.buttons.matching(NSPredicate(format: "label == %@", lang == "en" ? "Add asset" : "자산 추가"))
        return q.allElementsBoundByIndex.first { $0.isHittable && $0.frame.minY < 140 } ?? q.firstMatch
    }

    func uid() -> String { String(Int(Date().timeIntervalSince1970) % 100000) }
}
