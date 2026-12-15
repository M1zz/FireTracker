import XCTest

/// 스토어 설명이 약속한 일을 첫 화면부터 결과까지 따라간다(한국어 고정).
final class QACoreTests: QABase {

    /// 갓 설치한 앱: 질문 네 개에 답하면 퇴사일이 나온다. (설치 직후에만 의미가 있어 온보딩이 없으면 건너뛴다)
    func testA_OnboardingShowsQuitDate() throws {
        launch()
        guard app.buttons["시작하기"].waitForExistence(timeout: 5) else { throw XCTSkip("온보딩이 없음 — 새로 설치한 뒤에만") }
        app.buttons["시작하기"].tap()
        app.buttons["다음"].tap()
        replaceText(app.textFields["은퇴 후 한 달 생활비"], "3000000")
        replaceText(app.textFields["지금 나이"], "35")
        replaceText(app.textFields["그만두고 싶은 나이 (선택)"], "50")
        app.buttons["다음"].tap()
        replaceText(app.textFields["지금 순자산 (대략)"], "200000000")
        replaceText(app.textFields["매달 모으는 돈"], "2000000")
        app.buttons["내 퇴사일 보기"].tap()
        sleep(2)
        // 월 300만원 × 12 ÷ 4% = 9억원, 현재 2억원
        XCTAssertTrue(app.staticTexts["9억원"].exists, "목표 금액 9억원이 보여야 함")
        XCTAssertTrue(anyElement(labelContains: "그만둘 수 있어요").exists, "퇴사 예상 문장이 보여야 함")
        shot("onboarding-result")
        app.buttons["대시보드에서 보기"].tap()
        sleep(3)
        // 설치 직후 저절로 뜨는 창이 있는지 기록
        let popped = app.otherElements["PopoverDismissRegion"].exists || app.alerts.count > 0
        if popped { shot("onboarding-popup") }
        dismissPopups()
        XCTAssertTrue(anyElement(labelContains: "22%").exists, "대시보드 달성률 22% (2억/9억)")
        // 강제로 끄고 켜도 목표가 남는다
        relaunch()
        XCTAssertFalse(app.buttons["시작하기"].exists, "다시 켜면 온보딩이 또 나오면 안 됨")
        XCTAssertTrue(anyElement(labelContains: "22%").waitForExistence(timeout: 5), "다시 켠 대시보드에 달성률이 그대로")
    }

    /// 자산을 직접 추가 → 다시 켠 목록에 있다 → 금액을 고친다 → 다시 켜도 고친 금액 → 지운다 → 다시 켜도 없다.
    func testB_AssetAddEditDeletePersist() {
        launch(); skipOnboardingIfNeeded()
        let name = "QA자산\(uid())"
        tab(1)
        addAssetButton().tap()
        app.buttons["직접 추가"].tap()
        let nameField = field(placeholderBeginsWith: "이름")
        replaceText(nameField, name)
        replaceText(field(placeholderBeginsWith: "금액 (원)"), "12340000")
        app.navigationBars.buttons["저장"].tap()
        sleep(2)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(scrollTo(row), "추가한 자산이 목록에 보여야 함")
        XCTAssertTrue(row.label.contains("1,234만원"), "목록 금액: \(row.label)")

        relaunch(); tab(1)
        XCTAssertTrue(scrollTo(row), "다시 켠 뒤에도 자산이 있어야 함")

        row.tap()
        XCTAssertTrue(app.navigationBars["자산 편집"].waitForExistence(timeout: 5))
        let amount = field(placeholderBeginsWith: "금액 (원)")
        XCTAssertTrue(scrollTo(amount, max: 4), "편집 화면에 평가액 칸")
        XCTAssertTrue((amount.value as? String ?? "").contains("12,340,000"), "편집 화면 금액: \(String(describing: amount.value))")
        replaceText(amount, "56780000")
        app.navigationBars.buttons["저장"].tap()
        sleep(2)

        relaunch(); tab(1)
        XCTAssertTrue(scrollTo(row), "고친 뒤 다시 켜도 자산이 있어야 함")
        XCTAssertTrue(row.label.contains("5,678만원"), "고친 금액이 남아야 함: \(row.label)")

        swipeDelete(row)
        XCTAssertFalse(row.exists, "지운 자산은 목록에서 사라져야 함")
        relaunch(); tab(1)
        scrollTo(row, max: 5)
        XCTAssertFalse(row.exists, "다시 켜도 지운 자산이 없어야 함")
    }

    /// 내 목표에서 월 생활비를 바꾸면 FIRE 목표 금액이 다시 계산되고, 다시 켜도 남는다.
    func testC_GoalChangeRecalculatesAndPersists() {
        launch(); skipOnboardingIfNeeded()
        tab(2)
        app.buttons["내 목표"].tap()
        XCTAssertTrue(app.navigationBars["내 목표"].waitForExistence(timeout: 5))
        let spend = app.textFields.element(boundBy: 0)
        replaceText(spend, "4000000")
        app.staticTexts["FIRE 목표 금액"].tap() // 키보드 내리기
        sleep(1)
        // 400만 × 12 ÷ 4.0% = 12억원
        XCTAssertTrue(app.staticTexts["12억원"].waitForExistence(timeout: 3), "목표 금액이 12억원으로 바뀌어야 함")

        relaunch(); tab(2)
        app.buttons["내 목표"].tap()
        XCTAssertTrue(app.staticTexts["12억원"].waitForExistence(timeout: 5), "다시 켜도 12억원")
        XCTAssertEqual(app.textFields.element(boundBy: 0).value as? String, "4,000,000")
        // 되돌려 둔다
        replaceText(app.textFields.element(boundBy: 0), "3000000")
        app.staticTexts["FIRE 목표 금액"].tap()
        sleep(1)
    }

    /// 데모 데이터를 켜면 가상 인물의 자산이 보이고, 끄면 내 자산이 그대로 돌아온다.
    func testD_DemoToggleRestoresMyData() {
        launch(); skipOnboardingIfNeeded()
        let name = "QA데모\(uid())"
        tab(1)
        addAssetButton().tap()
        app.buttons["직접 추가"].tap()
        replaceText(field(placeholderBeginsWith: "이름"), name)
        replaceText(field(placeholderBeginsWith: "금액 (원)"), "1000000")
        app.navigationBars.buttons["저장"].tap()
        sleep(2)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(scrollTo(row))

        tab(4)
        let demo = app.switches["데모 데이터"].firstMatch
        XCTAssertTrue(scrollTo(demo), "설정에 데모 데이터 스위치")
        demo.switches.firstMatch.exists ? demo.switches.firstMatch.tap() : demo.tap()
        sleep(2)
        dismissPopups()
        tab(1)
        app.swipeDown(); app.swipeDown()
        scrollTo(row, max: 4)
        XCTAssertFalse(row.exists, "데모 중에는 내 자산이 보이지 않아야 함")
        shot("demo-assets")

        // 데모 중에는 맨 위 띠의 스위치로 끈다
        let banner = app.switches.allElementsBoundByIndex.first { $0.frame.minY < 140 && $0.isHittable }
        XCTAssertNotNil(banner, "데모 중 맨 위 띠에 끄기 스위치가 있어야 함")
        banner?.tap()
        sleep(2)
        dismissPopups()
        tab(1)
        app.swipeDown(); app.swipeDown()
        XCTAssertTrue(scrollTo(row), "데모를 끄면 내 자산이 돌아와야 함")

        // 정리
        swipeDelete(row)
    }

    /// 계산 탭: 질문을 고르면 계산기가 들어오고, 값을 바꾸면 답이 바뀌고, 다시 켜도 계산기가 남는다.
    func testE_LoanCalculatorAddPersists() {
        launch(); skipOnboardingIfNeeded()
        tab(3)
        let loanChip = app.buttons["대출"].firstMatch
        if !loanChip.exists {
            let q = app.staticTexts["대출을 받으면 매달 얼마씩 갚아야 하는지 궁금하신가요?"]
            XCTAssertTrue(scrollTo(q), "대출 질문이 보여야 함")
            let yes = app.buttons.matching(NSPredicate(format: "label == '네, 궁금해요'")).allElementsBoundByIndex
                .filter { $0.frame.minY > q.frame.maxY }.min { $0.frame.minY < $1.frame.minY }
            XCTAssertNotNil(yes)
            yes?.tap()
            sleep(1)
            app.buttons["추가하기"].tap()
            sleep(2)
        }
        XCTAssertTrue(loanChip.waitForExistence(timeout: 5), "대출 계산기가 계산 탭에 들어와야 함")
        loanChip.tap()
        sleep(1)
        let monthly = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH '만원'")).element(boundBy: 0)
        let before = monthlyPayment()
        XCTAssertNotNil(before, "월 상환액이 보여야 함")
        app.buttons["원금"].firstMatch.tap()
        let up = app.buttons["올리기"].firstMatch
        XCTAssertTrue(up.waitForExistence(timeout: 3))
        up.tap(); up.tap(); up.tap()
        sleep(1)
        let after = monthlyPayment()
        XCTAssertNotEqual(before, after, "원금을 올리면 월 상환액이 바뀌어야 함 (\(before ?? "-") → \(after ?? "-"))")
        _ = monthly

        relaunch(); tab(3)
        XCTAssertTrue(app.buttons["대출"].firstMatch.waitForExistence(timeout: 5), "다시 켜도 대출 계산기가 남아야 함")
    }

    private func monthlyPayment() -> String? {
        let label = app.staticTexts["월 상환액"]
        guard label.waitForExistence(timeout: 3) else { return nil }
        let below = app.staticTexts.allElementsBoundByIndex.filter {
            abs($0.frame.minX - label.frame.minX) < 4 && $0.frame.minY > label.frame.maxY && $0.frame.minY < label.frame.maxY + 40
        }
        return below.first?.label
    }

    /// 설정을 바꾸면 강제로 끄고 켠 뒤에도 남는다.
    func testF_SettingPersists() {
        launch(); skipOnboardingIfNeeded()
        tab(4)
        let sw = app.switches.matching(NSPredicate(format: "label BEGINSWITH '금액을 숫자로만 표시'")).firstMatch
        XCTAssertTrue(scrollTo(sw))
        let before = sw.value as? String
        (sw.switches.firstMatch.exists ? sw.switches.firstMatch : sw).tap()
        sleep(1)
        XCTAssertNotEqual(sw.value as? String, before, "스위치가 바뀌어야 함")
        relaunch(); tab(4)
        XCTAssertTrue(scrollTo(sw))
        XCTAssertNotEqual(sw.value as? String, before, "다시 켜도 바꾼 설정이 남아야 함")
        (sw.switches.firstMatch.exists ? sw.switches.firstMatch : sw).tap() // 되돌림
        sleep(1)
    }

    /// 백업 파일 내보내기를 누르면 저장 · 공유할 곳을 고르는 창이 뜬다(실제로 보내지는 않는다).
    func testG_BackupExportOpensShareSheet() {
        launch(); skipOnboardingIfNeeded()
        tab(4)
        let b = app.buttons["백업 파일 내보내기"]
        XCTAssertTrue(scrollTo(b))
        b.tap()
        sleep(3)
        let share = app.otherElements["ActivityListView"].exists
            || app.navigationBars["UIActivityContentView"].exists
            || app.buttons["파일에 저장"].exists
            || app.cells.matching(NSPredicate(format: "label CONTAINS '파일에 저장'")).count > 0
        shot("backup-export")
        XCTAssertTrue(share, "공유/저장 창이 떠야 함")
    }
}
