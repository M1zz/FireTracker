import XCTest

/// 언어마다 앱을 그 언어로 켜서 주요 화면의 글을 훑는다. 문구가 아니라 자리 · 종류로 찾는다.
final class QALocaleTests: QABase {

    /// 지금 화면(아래로 몇 번 내려가며)의 글 가운데 이상한 것을 모은다.
    func scan(_ screen: String, swipes: Int = 3) -> [String] {
        var seen = Set<String>()
        var bad: [String] = []
        let hangul = try! NSRegularExpression(pattern: "[가-힣]")
        let key = try! NSRegularExpression(pattern: "^[a-z][a-zA-Z0-9]*([._][a-zA-Z0-9]+)+$")
        for i in 0...swipes {
            let q = app.descendants(matching: .any).matching(NSPredicate(format: "elementType IN %@", [XCUIElement.ElementType.staticText.rawValue, XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.switch.rawValue]))
            for e in q.allElementsBoundByIndex where e.exists {
                for text in [e.label, (e.placeholderValue ?? "")] where !text.isEmpty && !seen.contains(text) {
                    seen.insert(text)
                    let r = NSRange(text.startIndex..., in: text)
                    // 사용자가 적은 이름(QA…, 온보딩이 만든 자산)은 빼고 본다
                    if text.hasPrefix("QA") { continue }
                    if lang == "en", hangul.firstMatch(in: text, range: r) != nil { bad.append("[\(screen)] 한글: \(text)") }
                    if key.firstMatch(in: text, range: r) != nil { bad.append("[\(screen)] 키 그대로: \(text)") }
                }
            }
            shot("\(lang)-\(screen)-\(i)")
            if i < swipes { app.swipeUp(); sleep(1) }
        }
        return bad
    }

    func report(_ bad: [String]) {
        let a = XCTAttachment(string: bad.joined(separator: "\n"))
        a.name = "\(lang)-problems"; a.lifetime = .keepAlways; add(a)
        for b in bad { print("QALOC \(b)") }
    }

    func runAllScreens() {
        launch()
        var bad: [String] = []
        // 설치 직후라면 온보딩부터
        let navLeft = app.navigationBars.buttons.element(boundBy: 0)
        bad += scan("first", swipes: 0)
        skipOnboardingIfNeeded()
        if app.navigationBars.buttons.count > 0, app.tabBars.buttons.count > 0, !app.tabBars.buttons.element(boundBy: 0).isHittable {
            navLeft.tap(); sleep(1); dismissPopups()
        }
        let names = ["dashboard", "assets", "journey", "calc", "settings"]
        for (i, n) in names.enumerated() {
            tab(i)
            app.swipeDown(); app.swipeDown()
            bad += scan(n, swipes: n == "settings" ? 5 : 3)
        }
        // 자산 추가 창(자산 탭 오른쪽 위 마지막 버튼)
        tab(1); app.swipeDown(); app.swipeDown()
        let topRight = app.buttons.allElementsBoundByIndex.filter { $0.frame.minY < 120 && $0.frame.minX > 300 && $0.isHittable }.first
        if let topRight {
            topRight.tap(); sleep(1)
            let menuFirst = app.buttons.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.minY > 70 && $0.frame.minY < 300 && $0.frame.minX > 100 }
            bad += scan("add-menu", swipes: 0)
            // 메뉴의 세 번째 항목 = 직접 추가
            if menuFirst.count >= 3 { menuFirst[2].tap(); sleep(2); bad += scan("add-asset", swipes: 2)
                app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(1) }
        }
        // 여정 › 내 목표 (오른쪽 위 버튼)
        tab(2); app.swipeDown(); app.swipeDown()
        if let goal = app.buttons.allElementsBoundByIndex.filter({ $0.frame.minY < 120 && $0.frame.minX > 250 && $0.isHittable }).first {
            goal.tap(); sleep(2); bad += scan("goal", swipes: 2)
            app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(1)
        }
        // 설정 › 첫 줄(요금제 화면) — 결제는 누르지 않는다
        tab(4); app.swipeDown(); app.swipeDown()
        if let plan = app.cells.element(boundBy: 0).buttons.firstMatch as XCUIElement?, plan.exists {
            plan.tap(); sleep(3); bad += scan("paywall", swipes: 3)
        }
        report(bad)
        XCTAssertTrue(bad.isEmpty, "번역 문제 \(bad.count)건:\n" + bad.prefix(30).joined(separator: "\n"))
    }

    func testEnglishScreens() {
        lang = "en"
        runAllScreens()
    }

    func testKoreanScreens() {
        lang = "ko"
        runAllScreens()
    }

    /// 영어로 갓 설치한 앱: 온보딩 → 결과 → 자산 추가 창 → 내 목표 → 요금제 화면의 글을 본다.
    func testEnglishFlows() {
        lang = "en"
        launch()
        var bad: [String] = []
        if app.buttons["Get Started"].waitForExistence(timeout: 5) {
            bad += scan("onb-1", swipes: 0)
            app.buttons["Get Started"].tap(); sleep(1)
            bad += scan("onb-2", swipes: 0)
            app.buttons.matching(NSPredicate(format: "label == 'Next'")).firstMatch.tap(); sleep(1)
            bad += scan("onb-3", swipes: 0)
            replaceText(app.textFields.element(boundBy: 0), "3000")
            replaceText(app.textFields.element(boundBy: 1), "35")
            replaceText(app.textFields.element(boundBy: 2), "50")
            app.buttons.matching(NSPredicate(format: "label == 'Next'")).firstMatch.tap(); sleep(1)
            bad += scan("onb-4", swipes: 0)
            replaceText(app.textFields.element(boundBy: 0), "200000")
            replaceText(app.textFields.element(boundBy: 1), "2000")
            app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'quit date'")).firstMatch.tap(); sleep(2)
            bad += scan("onb-result", swipes: 0)
            // 300 × 12 ÷ 4% = $900K
            XCTAssertTrue(anyElement(labelContains: "900").exists, "영어 결과에도 목표 금액(900K)이 보여야 함")
            let toDash = app.buttons.allElementsBoundByIndex.filter { $0.isHittable }.last
            toDash?.tap(); sleep(3)
            if app.otherElements["PopoverDismissRegion"].exists || app.alerts.count > 0 { shot("en-popup") ; bad += scan("popup", swipes: 0) }
            dismissPopups()
        } else {
            skipOnboardingIfNeeded()
        }
        tab(0); bad += scan("dash-data", swipes: 3)
        tab(1); app.swipeDown()
        if app.buttons["Add asset"].firstMatch.exists { app.buttons["Add asset"].firstMatch.tap() }
        else { app.buttons.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.minY < 130 && $0.frame.minX > 340 }.last?.tap() }
        sleep(1)
        bad += scan("add-menu", swipes: 0)
        let items = app.collectionViews.buttons.allElementsBoundByIndex.filter { $0.isHittable }
        if items.count >= 3 { items[2].tap(); sleep(2); bad += scan("add-asset", swipes: 3)
            app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(1) }
        else { app.swipeDown() }
        tab(2)
        if app.buttons["My Goals"].firstMatch.exists { app.buttons["My Goals"].firstMatch.tap(); sleep(2); bad += scan("goal", swipes: 2)
            app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(1) }
        tab(4); app.swipeDown(); app.swipeDown()
        let plan = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Plus'")).firstMatch
        if plan.exists { plan.tap(); sleep(3); bad += scan("paywall", swipes: 3) }
        report(bad)
        XCTAssertTrue(bad.isEmpty, "번역 문제 \(bad.count)건:\n" + bad.prefix(30).joined(separator: "\n"))
    }
}
