import XCTest

/// QA 에서 나온 버그가 다시 생기지 않는지 본다. 자산을 만들고 지우므로 시뮬레이터에서 돌린다.
final class RegressionTests: QABase {

    /// 자산 저장 → 자산 구성 도넛이 다시 그려진다. 예닐곱 번에 한 번 꺼지던 곳이라 여러 번 되풀이한다.
    func testSavingAssetsNeverCrashes() {
        launch(); skipOnboardingIfNeeded()
        let prefix = "구성\(uid())"
        tab(1)
        for (i, amount) in ["1", "12340000", "500", "900000000", "3", "70000", "45000000", "2"].enumerated() {
            let add = addAssetButton()
            XCTAssertTrue(add.waitForExistence(timeout: 5))
            add.tap()
            app.buttons["직접 추가"].tap()
            replaceText(field(placeholderBeginsWith: "이름"), "\(prefix)-\(i)")
            replaceText(field(placeholderBeginsWith: "금액 (원)"), amount)
            app.navigationBars.buttons["저장"].tap()
            sleep(2)
            XCTAssertEqual(app.state, .runningForeground, "\(i + 1)번째 자산을 저장하니 앱이 꺼졌다")
            app.swipeDown(); app.swipeDown()
        }
    }

    /// 영어로 1년은 "1 year" 다.
    func testOneYearIsSingularInEnglish() {
        lang = "en"
        launch()
        XCTAssertTrue(app.buttons["Get Started"].waitForExistence(timeout: 5), "새로 설치한 앱에서 돌린다")
        app.buttons["Get Started"].tap(); sleep(1)
        app.buttons["Next"].firstMatch.tap(); sleep(1)
        replaceText(app.textFields.element(boundBy: 0), "3000")
        replaceText(app.textFields.element(boundBy: 1), "35")
        replaceText(app.textFields.element(boundBy: 2), "50")
        app.buttons["Next"].firstMatch.tap(); sleep(1)
        replaceText(app.textFields.element(boundBy: 0), "200000")
        replaceText(app.textFields.element(boundBy: 1), "2000")
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'quit date'")).firstMatch.tap()
        XCTAssertTrue(anyElement(labelContains: "1 year earlier").waitForExistence(timeout: 5))
        XCTAssertFalse(anyElement(labelContains: "1 years").exists)
        shot("en-result")
    }

    /// 여정의 기간은 '내가 정한 나이까지' 라고 밝힌다 — 첫 화면의 '지금 속도면' 예상과 섞이지 않게.
    func testJourneySaysItCountsToMyOwnAge() {
        launch()
        XCTAssertTrue(app.buttons["시작하기"].waitForExistence(timeout: 5), "새로 설치한 앱에서 돌린다")
        app.buttons["시작하기"].tap(); sleep(1)
        app.buttons["다음"].firstMatch.tap(); sleep(1)
        replaceText(app.textFields.element(boundBy: 0), "3000000")
        replaceText(app.textFields.element(boundBy: 1), "35")
        replaceText(app.textFields.element(boundBy: 2), "54")
        app.buttons["다음"].firstMatch.tap(); sleep(1)
        replaceText(app.textFields.element(boundBy: 0), "200000000")
        replaceText(app.textFields.element(boundBy: 1), "2000000")
        app.buttons["내 퇴사일 보기"].tap()
        scrollTo(app.buttons["대시보드에서 보기"])
        app.buttons["대시보드에서 보기"].tap(); sleep(1)
        dismissPopups()
        tab(2)
        let line = anyElement(labelContains: "내가 정한 54세까지 19년")
        XCTAssertTrue(scrollTo(line))
        shot("journey")
    }
}
