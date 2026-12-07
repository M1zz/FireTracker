//
//  Currency.swift
//  FireTracker
//
//  표기 통화 — "이 앱에 적힌 숫자들의 단위".
//
//  고르는 것은 단위뿐이다. 적어 둔 금액은 통화를 바꿔도 환산하지 않는다.
//  원본은 `FireSettings.currencyCode`(iCloud · 백업에 실린다)이고, 여기 `current` 는
//  화면 밖(알림 · 단축어 · 시세 갱신)에서도 읽을 수 있게 App Group 에 비춰 둔 것이다.
//  이름과 기호는 Foundation 이 기기의 말로 준다 — 번역 파일에 통화 이름을 적지 않는다.
//

import Foundation

struct Currency: Identifiable, Hashable {
    let code: String
    /// 1 단위가 대략 몇 원인가. 기본값 · 슬라이더 범위의 자릿수를 맞추는 데만 쓴다(환산이 아니다).
    /// 1 · 2 · 5 로 시작하는 수만 쓴다 — 원화 기준 값을 나눠도 끝자리가 깔끔하게 남도록.
    let wonPerUnit: Double
    var id: String { code }

    static let krw = Currency(code: "KRW", wonPerUnit: 1)
    static let usd = Currency(code: "USD", wonPerUnit: 1_000)

    /// 고를 수 있는 통화 — 앱이 지원하는 25개 언어권을 덮는다.
    static let all: [Currency] = [
        krw, usd,
        Currency(code: "EUR", wonPerUnit: 1_000), Currency(code: "GBP", wonPerUnit: 2_000),
        Currency(code: "JPY", wonPerUnit: 10), Currency(code: "CNY", wonPerUnit: 200),
        Currency(code: "TWD", wonPerUnit: 50), Currency(code: "HKD", wonPerUnit: 200),
        Currency(code: "SGD", wonPerUnit: 1_000), Currency(code: "CAD", wonPerUnit: 1_000),
        Currency(code: "AUD", wonPerUnit: 1_000), Currency(code: "CHF", wonPerUnit: 2_000),
        Currency(code: "SEK", wonPerUnit: 100), Currency(code: "NOK", wonPerUnit: 100),
        Currency(code: "DKK", wonPerUnit: 200), Currency(code: "PLN", wonPerUnit: 500),
        Currency(code: "CZK", wonPerUnit: 50), Currency(code: "TRY", wonPerUnit: 20),
        Currency(code: "RUB", wonPerUnit: 20), Currency(code: "BRL", wonPerUnit: 200),
        Currency(code: "MXN", wonPerUnit: 50), Currency(code: "INR", wonPerUnit: 20),
        Currency(code: "THB", wonPerUnit: 50), Currency(code: "VND", wonPerUnit: 0.05),
        Currency(code: "IDR", wonPerUnit: 0.1), Currency(code: "AED", wonPerUnit: 500),
        Currency(code: "SAR", wonPerUnit: 500),
    ]

    /// 모르는 코드(옛 백업 · 빈 값)는 원화로 본다 — 이미 쓰던 사람은 아무것도 바뀌지 않는다.
    static func named(_ code: String?) -> Currency {
        all.first { $0.code == code } ?? krw
    }

    /// 기기 지역의 통화. 목록에 없으면 달러.
    static var ofDevice: Currency {
        all.first { $0.code == Locale.current.currency?.identifier } ?? usd
    }

    // MARK: 지금 통화

    private static let key = "currencyCode"
    private static var store: UserDefaults { UserDefaults(suiteName: FireSummary.appGroup) ?? .standard }

    /// 지금 통화. RootView 가 설정값과 맞춘다.
    static var current: Currency = named(store.string(forKey: key)) {
        didSet { if current != oldValue { store.set(current.code, forKey: key) } }
    }

    var isKRW: Bool { code == "KRW" }

    /// 한국 제도(건강보험 · 국민연금 · 연금계좌 · 이자과세 · 한국 물가 · 국내 증권사)를 전제로 한
    /// 화면을 보일지. 원화를 고른 사람에게만 보인다 — 다른 통화의 숫자에 한국 규칙을 대면 틀린 답이 나온다.
    static var koreanRules: Bool { current.isKRW }

    /// 자산 탭 같은 '돈' 자리의 SF Symbol 이름(뒤에 .fill 을 붙여 쓴다).
    var coinIcon: String { isKRW ? "wonsign.circle" : "banknote" }

    // MARK: 이름 · 기호

    /// "미국 달러" · "US Dollar" — 기기의 말로.
    var name: String { Locale.current.localizedString(forCurrencyCode: code) ?? code }

    /// 고르는 목록의 한 줄 — "미국 달러 (USD)".
    var label: String { "\(name) (\(code))" }

    /// "$" · "€" · "kr" — 이 기기가 그 통화를 적는 기호(짧은 꼴).
    var symbol: String { frame("").trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\u{00A0}\u{202F}\u{200F}\u{200E}"))) }

    /// 이 기기가 통화를 적는 틀("$0" · "0 €")에 수를 끼운다. 기호가 앞인지 뒤인지는 Foundation 이 안다.
    func frame(_ number: String) -> String {
        let zero = 0.formatted(.number)
        return 0.formatted(.currency(code: code).presentation(.narrow).precision(.fractionLength(0)))
            .replacingOccurrences(of: zero, with: number)
    }

    // MARK: 자릿수

    /// 원화 크기로 적힌 기본값 · 범위 · 걸음을 이 통화의 크기로. 3,600만원 → 36,000달러.
    func sized(_ won: Double) -> Double {
        guard !isKRW, won != 0 else { return won }
        let v = (won / wonPerUnit).rounded()
        return v == 0 ? (won > 0 ? 1 : -1) : v
    }

    func sized(_ range: ClosedRange<Double>) -> ClosedRange<Double> {
        sized(range.lowerBound)...sized(range.upperBound)
    }

    /// 입력 칸에 채워 두는 기본값("50000000" → "50000").
    func digits(_ won: Double) -> String { String(Int(sized(won))) }

    /// 원화 크기 문턱(세율 구간 등)에 견줄 때 — sized 의 거꾸로.
    func wonSized(_ amount: Double) -> Double { isKRW ? amount : amount * wonPerUnit }
}

// MARK: - 한국어 조사

extension String {
    /// 한국어 문장은 금액 뒤 조사를 "원"에 맞춰 적어 두었다("3,000원을"). 다른 통화를 고른 한국어 사용자에게는
    /// 그 통화 이름의 끝소리에 맞게 바꾼다 — "$3,000을" → "$3,000를"(달러를), "¥3,000을"(엔을)은 그대로.
    /// 원화이거나 한국어가 아니면 아무것도 하지 않는다.
    var josa: String {
        let c = Currency.current
        guard !c.isKRW, Locale.current.language.languageCode?.identifier == "ko",
              var name = Locale(identifier: "ko_KR").localizedString(forCurrencyCode: c.code) else { return self }
        // "일본 엔화" · "중국 위안화" 는 금액 뒤에서 "엔" · "위안" 으로 읽는다.
        if name.hasSuffix("화") { name.removeLast() }
        guard let last = name.unicodeScalars.last, (0xAC00...0xD7A3).contains(last.value) else { return self }
        let final = (last.value - 0xAC00) % 28      // 0 = 받침 없음, 8 = ㄹ
        guard final == 0 || final == 8 else { return self }
        let swaps: [(String, String)] = final == 0
            ? [("이에요", "예요"), ("으로", "로"), ("을", "를"), ("이", "가"), ("은", "는"), ("과", "와")]
            : [("으로", "로")]                       // ㄹ 받침: 루블로 · 헤알로
        let symbol = c.symbol.isEmpty ? "[0-9]" : NSRegularExpression.escapedPattern(for: c.symbol)
        var out = self
        for (from, to) in swaps {
            // 금액의 끝(숫자 · 만 · 억 · 조 · 천 · 기호) 바로 뒤, 낱말이 끝나는 자리의 조사만.
            out = out.replacingOccurrences(of: "(?<=[0-9만억조천]|\(symbol))\(from)(?=[\\s,.]|$)",
                                           with: to, options: .regularExpression)
        }
        return out
    }
}
