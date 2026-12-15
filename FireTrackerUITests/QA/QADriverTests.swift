import XCTest

/// 탐색 도구: QA_STEPS 환경변수(TEST_RUNNER_QA_STEPS)로 받은 단계를 차례로 한다.
/// 단계는 ';;' 로 나눈다. tap:라벨 · tapi:라벨#n · tapxy:x,y · type:글 · clear · dump · shot:이름
/// · wait:초 · kill · launch · back · swipeup · swipedown · lang:ko|en
final class QADriverTests: XCTestCase {
    func testDrive() throws {
        let env = ProcessInfo.processInfo.environment
        guard let steps = env["QA_STEPS"], !steps.isEmpty else { throw XCTSkip("QA_STEPS 없음") }
        let app = XCUIApplication()
        var lang = env["QA_LANG"] ?? "ko"
        func setArgs() {
            app.launchArguments = lang == "en"
                ? ["-AppleLanguages", "(en-US)", "-AppleLocale", "en_US"]
                : ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        }
        setArgs()
        app.launch()
        sleep(2)
        var n = 0
        for raw in steps.components(separatedBy: ";;") {
            let s = raw.trimmingCharacters(in: .whitespaces)
            let (cmd, arg): (String, String) = {
                if let i = s.firstIndex(of: ":") { return (String(s[..<i]), String(s[s.index(after: i)...])) }
                return (s, "")
            }()
            n += 1
            print("QASTEP \(n) \(s)")
            switch cmd {
            case "tap":
                let e = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR identifier == %@", arg, arg)).firstMatch
                if e.waitForExistence(timeout: 5) && e.isHittable { e.tap() } else { print("QAMISS \(arg)") }
            case "tapc":
                let e = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", arg)).firstMatch
                if e.waitForExistence(timeout: 5) { e.tap() } else { print("QAMISS \(arg)") }
            case "tapi":
                let p = arg.components(separatedBy: "#")
                let q = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", p[0]))
                let i = Int(p[1]) ?? 0
                if q.count > i { q.element(boundBy: i).tap() } else { print("QAMISS \(arg)") }
            case "tapxy":
                let p = arg.split(separator: ",").compactMap { Double($0) }
                app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: p[0], dy: p[1])).tap()
            case "type": app.typeText(arg)
            case "tapf": app.textFields.element(boundBy: Int(arg) ?? 0).tap()
            case "kbd": print("QAKBD", app.keyboards.count, app.textFields.element(boundBy: 0).value(forKey: "hasKeyboardFocus") ?? "-")
            case "swl":
                let e = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", arg)).firstMatch
                if e.waitForExistence(timeout: 5) { e.swipeLeft() } else { print("QAMISS swl \(arg)") }
            case "swfull":
                let e = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", arg)).firstMatch
                if e.waitForExistence(timeout: 5) {
                    e.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).press(forDuration: 0.05, thenDragTo: e.coordinate(withNormalizedOffset: CGVector(dx: -0.2, dy: 0.5)))
                } else { print("QAMISS swfull \(arg)") }
            case "taph":
                let e = app.buttons.matching(NSPredicate(format: "label == %@", arg)).allElementsBoundByIndex.first { $0.isHittable }
                if let e { print("QATAPH", e.frame); e.tap() } else { print("QAMISS taph \(arg)") }
            case "del": app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: Int(arg) ?? 1))
            case "val": print("QAVAL", app.textFields.element(boundBy: Int(arg) ?? 0).value ?? "nil")
            case "field":
                let p = arg.components(separatedBy: "|")
                let f = app.textFields[p[0]].firstMatch
                if f.waitForExistence(timeout: 5) {
                    f.tap()
                    if let v = f.value as? String, !v.isEmpty, v != f.placeholderValue { f.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count + 2)) }
                    f.typeText(p[1])
                } else { print("QAMISS field \(p[0])") }
            case "fieldi":
                let p = arg.components(separatedBy: "|")
                let f = app.textFields.element(boundBy: Int(p[0]) ?? 0)
                if f.waitForExistence(timeout: 5) {
                    f.tap()
                    if let v = f.value as? String, !v.isEmpty, v != f.placeholderValue { f.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count + 2)) }
                    f.typeText(p[1])
                } else { print("QAMISS fieldi \(p[0])") }
            case "btn":
                let e = app.buttons[arg].firstMatch
                if e.waitForExistence(timeout: 5) { e.tap() } else { print("QAMISS btn \(arg)") }
            case "clear":
                let f = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
                if let v = f.value as? String, !v.isEmpty { f.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count + 2)) }
            case "dump": print("QADUMP_BEGIN \(n)\n\(app.debugDescription)\nQADUMP_END")
            case "shot":
                let a = XCTAttachment(screenshot: app.screenshot()); a.name = arg; a.lifetime = .keepAlways; add(a)
            case "wait": sleep(UInt32(arg) ?? 1)
            case "kill": app.terminate()
            case "launch": setArgs(); app.launch(); sleep(2)
            case "lang": lang = arg
            case "back":
                let b = app.navigationBars.buttons.firstMatch
                if b.exists { b.tap() } else { print("QAMISS back") }
            case "swipeup": app.swipeUp()
            case "swipedown": app.swipeDown()
            default: print("QAUNKNOWN \(s)")
            }
            sleep(1)
        }
    }
}
