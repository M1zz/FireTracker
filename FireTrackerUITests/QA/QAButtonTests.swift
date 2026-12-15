import XCTest

/// 주요 화면의 누를 수 있는 것을 하나씩 눌러, 반응 없음 · 죽음 · 돌아갈 길 없음을 잡는다(한국어).
/// 결제 확정 · 데이터 전체 삭제 · 바깥 링크 · 피드백 보내기는 누르지 않는다.
final class QAButtonTests: QABase {

    let skip = ["선물", "응원", "구매 복원", "리뷰", "피드백", "개인정보", "지원 페이지", "신청하기", "복원", "지수 보기", "자산 탭으로"]

    func signature() -> String {
        // 요소가 사라지는 중에도 깨지지 않게 화면 계층 글 전체로 본다
        return app.debugDescription.components(separatedBy: "\n")
            .filter { $0.contains("label:") }.map { $0.replacingOccurrences(of: #"0x[0-9a-f]+"#, with: "", options: .regularExpression) }
            .joined(separator: "|")
    }

    /// 돌아가기를 시도한다. 탭 막대가 다시 눌리면 성공.
    func goBack() -> Bool {
        for _ in 0..<4 {
            if app.tabBars.buttons.element(boundBy: 0).isHittable && app.sheets.count == 0 && app.alerts.count == 0 { return true }
            if app.otherElements["PopoverDismissRegion"].exists { app.otherElements["PopoverDismissRegion"].tap(); sleep(1); continue }
            if app.alerts.count > 0 { let a = app.alerts.firstMatch; a.buttons.element(boundBy: a.buttons.count - 1).tap(); sleep(1); continue }
            let back = app.navigationBars.buttons["BackButton"]
            if back.exists && back.isHittable { back.tap(); sleep(1); continue }
            if let b = ["닫기", "완료", "취소", "Close", "Done"].compactMap({ hittableButton($0) }).first { b.tap(); sleep(1); continue }
            if let nb = app.navigationBars.buttons.allElementsBoundByIndex.first(where: { $0.isHittable }) { nb.tap(); sleep(1); continue }
            // 떠 있는 메뉴는 바깥 빈 곳(왼쪽 끝)을 눌러 닫는다
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap(); sleep(1)
            if app.tabBars.buttons.element(boundBy: 0).isHittable { continue }
            app.swipeDown(velocity: .fast); sleep(1)
        }
        return app.tabBars.buttons.element(boundBy: 0).isHittable
    }

    func pressAll(tabIndex: Int, screen: String, swipes: Int) -> [String] {
        var problems: [String] = []
        var done = Set<String>()
        tab(tabIndex)
        app.swipeDown(); app.swipeDown(); sleep(2)
        for page in 0...swipes {
            let labels = app.buttons.allElementsBoundByIndex
                .filter { $0.isHittable && !$0.label.isEmpty && $0.frame.minY > 50 && $0.frame.maxY < app.tabBars.firstMatch.frame.minY }
                .map { $0.label }
            for label in labels where !done.contains(label) {
                done.insert(label)
                if skip.contains(where: { label.contains($0) }) { continue }
                guard let b = hittableButton(label) else { continue }
                let before = signature()
                b.tap()
                sleep(2)
                if app.state != .runningForeground {
                    problems.append("[\(screen)] '\(label)' 누르자 앱이 꺼짐"); shot("crash-\(label)")
                    launch(); tab(tabIndex); continue
                }
                let changed = signature() != before || app.sheets.count > 0 || app.alerts.count > 0 || app.otherElements["PopoverDismissRegion"].exists
                    || app.navigationBars.count > 0 && app.navigationBars.buttons["BackButton"].exists
                    || app.keyboards.count > 0
                if !changed { print("QABTN 반응없음? [\(screen)] \(label)") }
                if !goBack() {
                    problems.append("[\(screen)] '\(label)' 뒤 돌아갈 길을 못 찾음"); shot("deadend-\(screen)")
                    app.terminate(); launch()
                }
                tab(tabIndex)
                for _ in 0..<page { app.swipeUp() }
                sleep(2)
            }
            app.swipeUp(); sleep(2)
        }
        return problems
    }

    func testDashboardButtons() {
        launch(); skipOnboardingIfNeeded()
        let p = pressAll(tabIndex: 0, screen: "대시보드", swipes: 3)
        for x in p { print("QABTN \(x)") }
        XCTAssertTrue(p.isEmpty, p.joined(separator: "\n"))
    }

    func testSettingsButtons() {
        launch(); skipOnboardingIfNeeded()
        let p = pressAll(tabIndex: 4, screen: "설정", swipes: 4)
        for x in p { print("QABTN \(x)") }
        XCTAssertTrue(p.isEmpty, p.joined(separator: "\n"))
    }

    func testJourneyButtons() {
        launch(); skipOnboardingIfNeeded()
        let p = pressAll(tabIndex: 2, screen: "여정", swipes: 2)
        for x in p { print("QABTN \(x)") }
        XCTAssertTrue(p.isEmpty, p.joined(separator: "\n"))
    }
}
