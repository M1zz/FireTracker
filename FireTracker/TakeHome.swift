//
//  TakeHome.swift
//  FireTracker
//
//  세전 연봉 → 세후. 나라마다 그 나라의 규칙으로 계산한다.
//
//  - 가정은 모든 나라가 같다: 독신 · 부양가족 없음 · 일반 근로자 · 표준 공제만 · 한 해 내내 거주.
//  - 숫자는 각 나라 정부 · 국세청 · 사회보험 기관의 공식 자료에서 확인한 것만 넣는다(출처는 나라마다 `sources`).
//    공식 계산기나 급여 계산기와 대표 연봉 2~3개를 견줘 맞은 나라만 `all` 에 있다.
//    확인하지 못한 나라는 넣지 않는다 — 그 나라 사람은 "세금 계산 안 함"(연봉을 세후로 보고 그대로 씀)이 된다.
//  - 근거 화면(TakeHomeView.swift)의 요율 · 구간 표는 계산에 쓰는 바로 그 값에서 만든다. 따로 적지 않는다.
//  - 제도 이름("Rentenversicherung" · "厚生年金")은 그 나라 말 그대로 둔다. 고유 이름이라 번역하지 않는다.
//  - 해가 바뀌면 그 나라의 숫자와 `year` 를 같이 고친다.
//

import Foundation

enum TakeHome {

    // MARK: 결과

    /// 연봉에서 떼는 항목 하나. 음수면 받는 돈(이탈리아의 지원금처럼).
    struct Line: Identifiable {
        let name: String
        let amount: Double
        var id: String { name }
    }

    struct Breakdown {
        let gross: Double
        let lines: [Line]
        var net: Double { gross - lines.reduce(0) { $0 + $1.amount } }
        /// 세금과 보험료로 나가는 비율.
        var rate: Double { gross > 0 ? 1 - net / gross : 0 }
    }

    // MARK: 근거

    /// 근거 표의 한 묶음 — 제목(제도 이름)과 그 아래 줄들(무엇 · 얼마).
    struct Basis: Identifiable {
        struct Row: Identifiable {
            let name: String
            let value: String
            var id: String { name + value }
        }
        let title: String
        let rows: [Row]
        var id: String { title }

        init(_ title: String, _ rows: [Row]) { self.title = title; self.rows = rows }
        init(_ title: String, _ pairs: (String, String)...) {
            self.init(title, pairs.map { Row(name: $0.0, value: $0.1) })
        }
    }

    struct Source: Identifiable {
        let title: String
        let url: String
        var id: String { url }
        init(_ title: String, _ url: String) { self.title = title; self.url = url }
    }

    /// 이 계산이 넣지 않은 것 — 나라마다 해당하는 것만 고른다.
    enum Excluded: Hashable {
        case regional, municipality, family, personal, pension, church, bonus, age

        var text: String {
            switch self {
            case .regional: return String(localized: "주 · 지방 정부가 따로 걷는 소득세")
            case .municipality: return String(localized: "사는 곳의 실제 지방세율 — 전국 평균으로 계산했어요")
            case .family:   return String(localized: "배우자 · 자녀 · 부양가족 공제")
            case .personal: return String(localized: "의료비 · 기부금 · 주택 같은 개인별 공제")
            case .pension:  return String(localized: "회사 연금 · 개인연금에 넣는 돈")
            case .church:   return String(localized: "교회세")
            case .bonus:    return String(localized: "상여금 · 비과세 수당")
            case .age:      return String(localized: "나이에 따라 달라지는 요율")
            }
        }
    }

    /// 결과를 크게 바꾸는 가정 · 빠진 것 — 근거 화면까지 가지 않아도 세후 금액 바로 아래에 한 줄로 보인다.
    enum Caveat {
        case stateTax, localAverage, shanghai, expatriate

        var text: String {
            switch self {
            case .stateTax: return String(localized: "주세는 넣지 않았어요. 실제 세후는 이보다 적어요.")
            case .localAverage: return String(localized: "지방세는 전국 평균으로 계산했어요. 사는 곳에 따라 달라요.")
            case .shanghai: return String(localized: "상하이 기준이에요. 도시마다 사회보험료가 달라요.")
            case .expatriate: return String(localized: "외국인 근로자 기준이에요. 자국민은 연금 보험료를 따로 내요.")
            }
        }
    }

    // MARK: 나라

    struct Country: Identifiable {
        /// ISO 지역 코드("KR").
        let region: String
        let currency: String
        /// 규칙의 기준 연도("2026" · "2026/27").
        let year: String
        let basis: [Basis]
        let excluded: [Excluded]
        var caveat: Caveat? = nil
        let sources: [Source]
        let lines: (Double) -> [Line]

        var id: String { region }
        /// "독일" · "Germany" — 기기의 말로.
        var name: String { Locale.current.localizedString(forRegionCode: region) ?? region }

        func breakdown(_ gross: Double) -> Breakdown {
            let g = max(0, gross)
            return Breakdown(gross: g, lines: lines(g).filter { abs($0.amount) >= 0.5 })
        }

        /// 제보에 싣는 줄 — 나라 · 기준 연도 · 세전 · 계산된 세후. 그 밖의 것은 싣지 않는다.
        func reportLines(_ b: Breakdown) -> [String] {
            ["Take-home: \(region) \(year)",
             "Gross: \(Int(b.gross.rounded())) \(currency)",
             "Net: \(Int(b.net.rounded())) \(currency)"]
        }
    }

    // MARK: 고르기

    /// 계산기에 저장되는 값 — 빈 값은 '알아서', `off` 는 '세금 계산 안 함', 그 밖은 지역 코드.
    static let storageKey = "sim.life.taxRegion"
    static let off = "-"

    /// 지금 표기 통화를 쓰는 나라들. 유로처럼 여럿이면 사용자가 고른다.
    static var choices: [Country] { all.filter { $0.currency == Currency.current.code } }

    /// 세금 기준 나라. 고른 나라 → 기기 지역 → 그 통화를 쓰는 나라가 하나뿐이면 그 나라 순서로 찾는다.
    /// 유로처럼 나라가 여럿인데 기기 지역이 목록에 없으면 짐작하지 않는다 — nil(세금 계산 안 함).
    static func country(saved: String) -> Country? {
        guard saved != off else { return nil }
        let same = choices
        return same.first { $0.region == saved }
            ?? same.first { $0.region == Locale.current.region?.identifier }
            ?? (same.count == 1 ? same.first : nil)
    }

    // MARK: 함께 쓰는 조각

    /// 수 — 근거 표에 적는 꼴.
    static func num(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...2))) }
    static func pct(_ r: Double) -> String { (r * 100).formatted(.number.precision(.fractionLength(0...3))) + "%" }

    /// 손으로 적은 근거 글("5,300 + 1.95%") 속의 수를 기기의 표기로 — `num` · `pct` 로 만든 줄과 같은 꼴이 되게.
    /// 쉼표로 끊었거나 소수점이 있는 수만 바꾼다. 연도 · 법 번호 같은 맨 정수는 그대로 둔다.
    static func local(_ text: String) -> String {
        text.replacing(#/\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+\.\d+/#) { match in
            let plain = match.output.replacing(",", with: "")
            guard let value = Double(plain) else { return String(match.output) }
            let decimals = plain.split(separator: ".").dropFirst().first?.count ?? 0
            return value.formatted(.number.precision(.fractionLength(decimals)))
        }
    }

    /// 상한 · 하한이 있는 요율 — `over` 를 넘는 몫부터 `upTo` 까지에 `rate`.
    struct Levy {
        let name: String
        let rate: Double
        var over = 0.0
        var upTo = Double.infinity

        init(_ name: String, _ rate: Double, over: Double = 0, upTo: Double = .infinity) {
            self.name = name; self.rate = rate; self.over = over; self.upTo = upTo
        }

        func amount(_ base: Double) -> Double { max(0, min(base, upTo) - over) * rate }
        func line(_ base: Double) -> Line { Line(name: name, amount: amount(base)) }
        var row: Basis.Row {
            let parts = [pct(rate), over > 0 ? "> \(num(over))" : nil, upTo.isFinite ? "≤ \(num(upTo))" : nil]
            return .init(name: name, value: parts.compactMap { $0 }.joined(separator: " · "))
        }
    }

    /// 누진 구간 — (여기까지, 세율). 마지막 구간은 `.infinity`.
    struct Brackets {
        let steps: [(upTo: Double, rate: Double)]
        init(_ steps: (Double, Double)...) { self.steps = steps.map { (upTo: $0.0, rate: $0.1) } }

        func tax(_ income: Double) -> Double {
            var lower = 0.0, total = 0.0
            for s in steps where income > lower {
                total += (min(income, s.upTo) - lower) * s.rate
                lower = s.upTo
            }
            return total
        }

        var rows: [Basis.Row] {
            var lower = 0.0
            return steps.map { s in
                defer { lower = s.upTo }
                return .init(name: s.upTo.isFinite ? "\(num(lower)) – \(num(s.upTo))" : "> \(num(lower))", value: pct(s.rate))
            }
        }
    }

    /// 표로 주어진 값 — 구간마다 (여기까지, 그 구간의 값을 내는 식). 근로소득공제처럼 구간별 식이 다른 것.
    static func piecewise(_ x: Double, _ steps: [(upTo: Double, value: (Double) -> Double)]) -> Double {
        for s in steps where x <= s.upTo { return s.value(x) }
        return 0
    }

    // MARK: 넣은 나라

    /// 넣은 나라 — 같은 통화 안에서는 앞에 선 나라가 대표다(유로 → 독일).
    /// 스위스는 넣지 않았다 — 칸톤 · 게마인데마다 세금이 달라 같은 연봉(10만 프랑)의 세후가 추크와 베른 사이에서 15% 벌어진다.
    static let all: [Country] = [
        korea, unitedStates, unitedKingdom, japan,
        germany, france, italy, spain, netherlands,
        singapore, hongKong, canada, australia, norway, poland, czechia,
        greece, turkey, russia, brazil, mexico, thailand, vietnam, indonesia,
        sweden, denmark, finland,
        taiwan, china, india, unitedArabEmirates, saudiArabia,
    ]
}

// MARK: - 독일 · 프랑스 · 네덜란드

extension TakeHome {
    /// 독일 2026 — Steuerklasse I, 자녀 없음, 법정 건강보험(평균 추가보험료 2.9%).
    /// BMF Lohnsteuerrechner 2026 과 4만 · 7만 · 12만 유로에서 세액이 1유로 안쪽으로 맞는다.
    static let germany: Country = {
        let pensionCap = 101_400.0, healthCap = 69_750.0
        let rv = Levy("Rentenversicherung", 0.093, upTo: pensionCap)
        let alv = Levy("Arbeitslosenversicherung", 0.013, upTo: pensionCap)
        let kv = Levy("Krankenversicherung", 0.0875, upTo: healthCap)
        let pv = Levy("Pflegeversicherung", 0.024, upTo: healthCap)
        let allowance = 12_348.0, pauschbetrag = 1_230.0, sonderausgaben = 36.0
        let soliFree = 20_350.0

        // §32a EStG 2026.
        func tariff(_ x: Double) -> Double {
            switch x {
            case ...allowance: return 0
            case ...17_799:
                let y = (x - allowance) / 10_000
                return ((914.51 * y + 1_400) * y).rounded(.down)
            case ...69_878:
                let z = (x - 17_799) / 10_000
                return ((173.10 * z + 2_397) * z + 1_034.87).rounded(.down)
            case ...277_825: return (0.42 * x - 11_135.63).rounded(.down)
            default:         return (0.45 * x - 19_470.38).rounded(.down)
            }
        }

        return .init(
            region: "DE", currency: "EUR", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [rv.row, alv.row, kv.row, pv.row]),
                Basis("Einkommensteuer (§ 32a EStG)",
                      ("Grundfreibetrag", num(allowance)),
                      ("Arbeitnehmer-Pauschbetrag", num(pauschbetrag)),
                      ("Sonderausgaben-Pauschbetrag", num(sonderausgaben)),
                      ("Vorsorgepauschale", local("RV 9.3% · KV 8.45% · PV 2.4%")),
                      ("\(num(allowance)) – \(num(69_878))", "14% – 42%"),
                      (local("69,879 – 277,825"), "42%"),
                      (local("> 277,825"), "45%")),
                Basis("Solidaritätszuschlag", ("> \(num(soliFree)) Einkommensteuer", local("5.5% (max. 11.9%)"))),
            ],
            excluded: [.church, .family, .personal, .pension, .bonus],
            sources: [
                Source("Einkommensteuergesetz § 32a", "https://www.gesetze-im-internet.de/estg/__32a.html"),
                Source("Einkommensteuergesetz § 39b", "https://www.gesetze-im-internet.de/estg/__39b.html"),
                Source("Deutsche Rentenversicherung — Rechengrößen 2026", "https://www.deutsche-rentenversicherung.de/DRV/DE/Ueber-uns-und-Presse/Presse/Meldungen/2025/250910-sv-rechengroessen-vo-2026.html"),
                Source("BMF Lohn- und Einkommensteuerrechner", "https://www.bmf-steuerrechner.de"),
            ],
            lines: { g in
                // Vorsorgepauschale: 연금 전액 + 건강보험(병가수당 뺀 14.0% 기준) + 요양. 실업보험은 1,900 한도 안에서만.
                let kvDeductible = min(g, healthCap) * 0.0845
                let alvDeductible = max(0, min(alv.amount(g), 1_900 - kvDeductible - pv.amount(g)))
                let taxable = max(0, g - pauschbetrag - sonderausgaben - rv.amount(g) - kvDeductible - pv.amount(g) - alvDeductible)
                let tax = tariff(taxable.rounded(.down))
                let soli = max(0, min(0.055 * tax, 0.119 * (tax - soliFree)))
                return [rv.line(g), alv.line(g), kv.line(g), pv.line(g),
                        Line(name: "Einkommensteuer", amount: tax),
                        Line(name: "Solidaritätszuschlag", amount: soli)]
            })
    }()

    /// 프랑스 — 사회보험료는 2026, 소득세는 확정된 가장 최근 barème(2025년 소득분). non-cadre, 1 part.
    /// URSSAF mon-entreprise(보험료)와 impots.gouv 시뮬레이터(세금)와 3만 · 5만 · 10만 유로에서 맞는다.
    static let france: Country = {
        let pass = 48_060.0
        let vieillesseCapped = Levy("Assurance vieillesse plafonnée", 0.069, upTo: pass)
        let vieillesse = Levy("Assurance vieillesse déplafonnée", 0.004)
        let t1 = Levy("Agirc-Arrco + CEG (T1)", 0.0315 + 0.0086, upTo: pass)
        let t2 = Levy("Agirc-Arrco + CEG (T2)", 0.0864 + 0.0108, over: pass, upTo: 8 * pass)
        let cetRate = 0.0014
        let csgDeductible = 0.068, csgRest = 0.024 + 0.005
        let scale = Brackets((11_600, 0), (29_579, 0.11), (84_577, 0.30), (181_917, 0.41), (.infinity, 0.45))

        return .init(
            region: "FR", currency: "EUR", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [
                    vieillesseCapped.row, vieillesse.row, t1.row, t2.row,
                    .init(name: "CET", value: "\(pct(cetRate)) · > \(num(pass))"),
                    .init(name: "CSG + CRDS", value: "\(pct(csgDeductible + csgRest)) × \(pct(0.9825))"),
                ]),
                Basis("Impôt sur le revenu (revenus 2025, 1 part)",
                      [.init(name: "Déduction forfaitaire", value: local("10% (509 – 14,555)"))] + scale.rows
                      + [.init(name: "Décote", value: local("897 − 45.25%"))]),
            ],
            excluded: [.family, .personal, .pension, .bonus],
            sources: [
                Source("URSSAF — Taux de cotisations du secteur privé", "https://www.urssaf.fr/accueil/outils-documentation/taux-baremes/taux-cotisations-secteur-prive.html"),
                Source("Service-Public — Barème de l’impôt sur le revenu", "https://www.service-public.gouv.fr/particuliers/vosdroits/F34328"),
                Source("Service-Public — Déduction de 10 %", "https://www.service-public.gouv.fr/particuliers/vosdroits/F1989"),
                Source("impots.gouv.fr — Simulateur", "https://simulateur-ir-ifi.impots.gouv.fr/calcul_impot/2026/simplifie/index.htm"),
            ],
            lines: { g in
                let retraite = vieillesseCapped.amount(g) + vieillesse.amount(g)
                // CET 는 급여가 PASS 를 넘을 때 전체(8 PASS 까지)에 붙는다.
                let complementaire = t1.amount(g) + t2.amount(g) + (g > pass ? min(g, 8 * pass) * cetRate : 0)
                let csgBase = 0.9825 * min(g, 4 * pass) + max(0, g - 4 * pass)
                let imposable = g - retraite - complementaire - csgBase * csgDeductible
                let taxable = (imposable - min(14_555, max(509, imposable * 0.10))).rounded()
                var tax = scale.tax(max(0, taxable))
                if tax <= 1_982 { tax = max(0, tax - (897 - 0.4525 * tax)) }
                return [Line(name: "Assurance vieillesse", amount: retraite),
                        Line(name: "Retraite complémentaire (Agirc-Arrco)", amount: complementaire),
                        Line(name: "CSG + CRDS", amount: csgBase * (csgDeductible + csgRest)),
                        Line(name: "Impôt sur le revenu", amount: tax.rounded())]
            })
    }()

    /// 네덜란드 2026 — AOW 나이 전. 사회보험(volksverzekeringen)은 box 1 첫 구간 세율에 들어 있다.
    /// Belastingdienst 2026 표로 4만 · 7만 · 12만 유로를 계산해 급여 계산기와 1유로 안쪽으로 맞는다.
    static let netherlands: Country = {
        let box1 = Brackets((38_883, 0.3575), (78_426, 0.3756), (.infinity, 0.495))
        let generalMax = 3_115.0, generalFrom = 29_736.0, generalRate = 0.06398
        func generalCredit(_ x: Double) -> Double { max(0, generalMax - generalRate * max(0, x - generalFrom)) }
        func labourCredit(_ x: Double) -> Double {
            piecewise(x, [
                (11_965, { 0.08324 * $0 }),
                (25_845, { 996 + 0.31009 * ($0 - 11_965) }),
                (45_592, { 5_300 + 0.0195 * ($0 - 25_845) }),
                (132_920, { 5_685 - 0.0651 * ($0 - 45_592) }),
            ])
        }

        return .init(
            region: "NL", currency: "EUR", year: "2026",
            basis: [
                Basis("Inkomstenbelasting box 1 (incl. volksverzekeringen)", box1.rows),
                Basis("Algemene heffingskorting",
                      ("≤ \(num(generalFrom))", num(generalMax)),
                      ("> \(num(generalFrom))", "− \(pct(generalRate))")),
                Basis("Arbeidskorting",
                      (local("≤ 11,965"), local("8.324%")),
                      (local("11,965 – 25,845"), local("996 + 31.009%")),
                      (local("25,845 – 45,592"), local("5,300 + 1.95%")),
                      (local("45,592 – 132,920"), local("5,685 − 6.51%"))),
            ],
            excluded: [.pension, .family, .personal, .bonus],
            sources: [
                Source("Belastingdienst — Tabel arbeidskorting 2026", "https://www.belastingdienst.nl/wps/wcm/connect/bldcontentnl/belastingdienst/prive/inkomstenbelasting/heffingskortingen_boxen_tarieven/heffingskortingen/arbeidskorting/tabel-arbeidskorting-2026"),
                Source("Belastingdienst — Tabel algemene heffingskorting 2026", "https://www.belastingdienst.nl/wps/wcm/connect/bldcontentnl/belastingdienst/prive/inkomstenbelasting/heffingskortingen_boxen_tarieven/heffingskortingen/algemene_heffingskorting/tabel-algemene-heffingskorting-2026"),
                Source("Rijksoverheid — Inkomstenbelasting", "https://www.rijksoverheid.nl/onderwerpen/inkomstenbelasting/soorten-inkomstenbelasting"),
            ],
            lines: { g in
                [Line(name: "Loonheffing (box 1)", amount: max(0, box1.tax(g) - generalCredit(g) - labourCredit(g)))]
            })
    }()
}

// MARK: - 스페인 · 이탈리아

extension TakeHome {
    /// 스페인 2026 — 무기계약, 일반 원천징수표(국가분 × 2). AEAT 2026 원천징수 알고리즘 그대로.
    /// 급여 계산기(2026 원천징수 기준)와 2.5만 · 4만 · 6만 유로에서 1유로 안쪽으로 맞는다.
    static let spain: Country = {
        let cap = 61_214.40
        let social = Levy("Seguridad Social (contingencias comunes, desempleo, FP, MEI)", 0.065, upTo: cap)
        // Cuota de solidaridad — 최고 기준액을 넘는 급여의 근로자 몫.
        let solidarity = [Levy("≤ +10%", 0.0019, over: cap, upTo: 67_335.84),
                          Levy("≤ +50%", 0.0021, over: 67_335.84, upTo: 91_821.60),
                          Levy("> +50%", 0.0024, over: 91_821.60)]
        let scale = Brackets((12_450, 0.19), (20_200, 0.24), (35_200, 0.30), (60_000, 0.37), (300_000, 0.45), (.infinity, 0.47))
        let expenses = 2_000.0, personalMinimum = 5_550.0, exemptUpTo = 15_876.0

        func workReduction(_ net: Double) -> Double {
            piecewise(net, [
                (14_852, { _ in 7_302 }),
                (17_673.52, { 7_302 - 1.75 * ($0 - 14_852) }),
                (19_747.50, { 2_364.34 - 1.14 * ($0 - 17_673.52) }),
            ])
        }
        // 최저임금 근처 공제(RDL 5/2026) — 연말 신고 때 세액에서 뺀다.
        func lowPayCredit(_ g: Double) -> Double {
            piecewise(g, [(17_094, { _ in 590.89 }), (20_048.45, { 590.89 - 0.2 * ($0 - 17_094) })])
        }

        return .init(
            region: "ES", currency: "EUR", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [social.row] + solidarity.map {
                    .init(name: "Cuota de solidaridad \($0.name)", value: pct($0.rate))
                }),
                Basis("IRPF (escala estatal × 2)",
                      [.init(name: "Gastos deducibles", value: num(expenses)),
                       .init(name: "Reducción por rendimientos del trabajo", value: local("≤ 7,302 (< 19,747.50)")),
                       .init(name: "Mínimo personal", value: num(personalMinimum))] + scale.rows),
            ],
            excluded: [.family, .personal, .pension, .bonus],
            sources: [
                Source("Agencia Tributaria — Algoritmo de retenciones 2026", "https://sede.agenciatributaria.gob.es/static_files/Sede/Programas_ayuda/Retenciones/2026/Algoritmo%20Retenciones-2026_10sept.pdf"),
                Source("Agencia Tributaria — Real Decreto-ley 5/2026", "https://sede.agenciatributaria.gob.es/static_files/Sede/Actualidad/Novedades/2026/BOLINFORM%20_RDL_5_2026.pdf"),
                Source("Seguridad Social — Bases y tipos de cotización 2026", "https://www.seg-social.es/wps/portal/wss/internet/Trabajadores/CotizacionRecaudacionTrabajadores/36537"),
            ],
            lines: { g in
                let ss = social.amount(g) + solidarity.reduce(0) { $0 + $1.amount(g) }
                let net = g - ss
                let base = max(0, net - expenses - workReduction(net))
                // 최저생계비는 과표가 아니라 세액에서 뺀다. 낮은 급여는 (급여 − 면제 한도) × 43% 를 넘지 않는다.
                var tax = max(0, scale.tax(base) - scale.tax(personalMinimum))
                tax = min(tax, max(0, g - exemptUpTo) * 0.43)
                tax = max(0, tax - lowPayCredit(g))
                return [Line(name: "Seguridad Social", amount: ss), Line(name: "IRPF", amount: tax)]
            })
    }()

    /// 이탈리아 2026 — 무기계약, 지방 부가세(addizionali) 제외.
    /// 급여 계산기(2026)와 2.5만 · 4만 유로에서 1유로 안쪽, 8만 유로에서 0.3%(그 계산기가 1% 추가분을 빼먹은 차이).
    static let italy: Country = {
        let inps = Levy("INPS (IVS)", 0.0919, upTo: 122_295)
        let inpsExtra = Levy("INPS (IVS) +1%", 0.01, over: 56_224, upTo: 122_295)
        let irpef = Brackets((28_000, 0.23), (50_000, 0.33), (.infinity, 0.43))

        func workCredit(_ r: Double) -> Double {
            piecewise(r, [
                (15_000, { _ in 1_955 }),
                (28_000, { 1_910 + 1_190 * (28_000 - $0) / 13_000 }),
                (50_000, { 1_910 * (50_000 - $0) / 22_000 }),
            ]) + (r > 25_000 && r <= 35_000 ? 65 : 0)
        }
        // Cuneo fiscale: 2만 유로까지는 받는 돈(비과세), 그 위 4만 유로까지는 세액공제.
        func wedgeCredit(_ r: Double) -> Double {
            r <= 20_000 ? 0 : piecewise(r, [(32_000, { _ in 1_000 }), (40_000, { 1_000 * (40_000 - $0) / 8_000 })])
        }
        func wedgeBonus(_ r: Double) -> Double {
            piecewise(r, [(8_500, { $0 * 0.071 }), (15_000, { $0 * 0.053 }), (20_000, { $0 * 0.048 })])
        }

        return .init(
            region: "IT", currency: "EUR", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [inps.row, inpsExtra.row]),
                Basis("IRPEF", irpef.rows + [
                    .init(name: "Detrazione per lavoro dipendente", value: local("≤ 1,955 (< 50,000)")),
                    .init(name: "Ulteriore detrazione (cuneo fiscale)", value: local("≤ 1,000 (20,000 – 40,000)")),
                    .init(name: "Somma integrativa (cuneo fiscale)", value: local("7.1% / 5.3% / 4.8% (≤ 20,000)")),
                    .init(name: "Trattamento integrativo", value: local("1,200 (≤ 15,000)")),
                ]),
            ],
            excluded: [.regional, .family, .personal, .pension, .bonus],
            sources: [
                Source("INPS — Circolare n. 6 del 30/01/2026", "https://www.inps.it"),
                Source("Ministero del Lavoro — Legge di Bilancio 2026", "https://lavoro.gov.it/notizie/pagine/legge-di-bilancio-2026-le-principali-misure-lavoratori-imprese-e-famiglie"),
                Source("Agenzia delle Entrate", "https://www.agenziaentrate.gov.it"),
            ],
            lines: { g in
                let social = inps.amount(g) + inpsExtra.amount(g)
                let r = g - social
                let gross = irpef.tax(r)
                let tax = max(0, gross - workCredit(r) - wedgeCredit(r))
                let integrativo = r <= 15_000 && gross > workCredit(r) - 75 ? 1_200.0 : 0
                return [Line(name: "INPS", amount: social), Line(name: "IRPEF", amount: tax),
                        Line(name: "Somma integrativa + trattamento integrativo", amount: -(wedgeBonus(r) + integrativo))]
            })
    }()
}

// MARK: - 싱가포르 · 홍콩

extension TakeHome {
    /// 싱가포르 — 2026년 소득(YA2027 세율표), 시민 · 영주권자, 55세 이하. 월급만(상여 없음).
    /// IRAS 세율표와 CPF 2026 상한으로 6만 · 10만 · 20만 달러를 계산했고, 10만에서 급여 계산기와 맞는다.
    static let singapore: Country = {
        let cpf = Levy("CPF (Singapore Citizen / PR, ≤ 55)", 0.20, upTo: 8_000 * 12)
        let relief = 1_000.0
        let rates = Brackets((20_000, 0), (30_000, 0.02), (40_000, 0.035), (80_000, 0.07), (120_000, 0.115),
                             (160_000, 0.15), (200_000, 0.18), (240_000, 0.19), (280_000, 0.195), (320_000, 0.20),
                             (500_000, 0.22), (1_000_000, 0.23), (.infinity, 0.24))
        return .init(
            region: "SG", currency: "SGD", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [cpf.row]),
                Basis("Income tax (resident)",
                      [.init(name: "Earned income relief", value: num(relief)),
                       .init(name: "CPF relief", value: "100%")] + rates.rows),
            ],
            excluded: [.age, .bonus, .family, .personal],
            sources: [
                Source("IRAS — Individual income tax rates", "https://www.iras.gov.sg/taxes/individual-income-tax/basics-of-individual-income-tax/tax-residency-and-tax-rates/individual-income-tax-rates"),
                Source("IRAS — Earned income relief", "https://www.iras.gov.sg/taxes/individual-income-tax/basics-of-individual-income-tax/tax-reliefs-rebates-and-deductions/tax-reliefs/earned-income-relief"),
                Source("CPF Board — Changes in 2026", "https://www.cpf.gov.sg/member/infohub/news/news-releases/cpf-related-changes-taking-place-in-2026-what-you-need-to-know"),
            ],
            lines: { g in
                [cpf.line(g), Line(name: "Income tax", amount: rates.tax(max(0, g - relief - cpf.amount(g))))]
            })
    }()

    /// 홍콩 2026/27 — 기본공제 145,000. 일회성 세금 감면은 넣지 않는다.
    /// IRD 의 2026/27 예시(독신 · 소득 38만)와 같은 식이다.
    static let hongKong: Country = {
        let mpfRate = 0.05, mpfFloor = 7_100.0 * 12, mpfCap = 18_000.0
        let allowance = 145_000.0
        let rates = Brackets((50_000, 0.02), (100_000, 0.06), (150_000, 0.10), (200_000, 0.14), (.infinity, 0.17))
        let standard = Brackets((5_000_000, 0.15), (.infinity, 0.16))
        return .init(
            region: "HK", currency: "HKD", year: "2026/27",
            basis: [
                Basis(String(localized: "사회보험료"),
                      ("MPF", "\(pct(mpfRate)) · ≥ \(num(mpfFloor)) · max. \(num(mpfCap))")),
                Basis("Salaries tax",
                      [.init(name: "Basic allowance", value: num(allowance)),
                       .init(name: "MPF deduction", value: "≤ \(num(mpfCap))")] + rates.rows
                      + [.init(name: "Standard rate (max.)", value: local("15% / 16% (> 5,000,000)"))]),
            ],
            excluded: [.family, .personal, .bonus],
            sources: [
                Source("IRD — Allowances, deductions and tax rate table", "https://www.ird.gov.hk/eng/pdf/pam61e.pdf"),
                Source("IRD — 2026/27 examples", "https://www.ird.gov.hk/eng/pdf/2026/example2627.pdf"),
                Source("MPFA — Mandatory contributions", "https://www.mpfa.org.hk/en/mpf-system/mandatory-contributions/employees"),
            ],
            lines: { g in
                let mpf = g < mpfFloor ? 0 : min(mpfCap, g * mpfRate)
                let tax = min(rates.tax(max(0, g - mpf - allowance)), standard.tax(g - mpf))
                return [Line(name: "MPF", amount: mpf), Line(name: "Salaries tax", amount: tax)]
            })
    }()
}

// MARK: - 한국 · 일본

extension TakeHome {
    /// 한국 2026년 귀속 — 4대 보험과 연말정산 식 그대로(비과세 수당 없음).
    /// 급여 계산기(간이세액표 · 식대 비과세 월 20만원 가정)와 연봉 3천만~2억에서 2% 안쪽으로 맞는다.
    static let korea: Country = {
        // 국민연금 기준소득월액 상한은 7월에 바뀐다(637만 → 659만) — 여섯 달씩 더한 한 해 상한.
        let pension = Levy("국민연금", 0.0475, upTo: (6_370_000 + 6_590_000) * 6)
        // 건강보험 본인 몫 월 상한 4,591,740원.
        let health = Levy("건강보험", 0.03595, upTo: 4_591_740 * 12 / 0.03595)
        let careRatio = 0.9448 / 7.19
        let employment = Levy("고용보험", 0.009)
        let personal = 1_500_000.0, standardCredit = 130_000.0
        let scale = Brackets((14_000_000, 0.06), (50_000_000, 0.15), (88_000_000, 0.24), (150_000_000, 0.35),
                             (300_000_000, 0.38), (500_000_000, 0.40), (1_000_000_000, 0.42), (.infinity, 0.45))

        func earnedDeduction(_ g: Double) -> Double {
            min(20_000_000, piecewise(g, [
                (5_000_000, { $0 * 0.7 }),
                (15_000_000, { 3_500_000 + ($0 - 5_000_000) * 0.4 }),
                (45_000_000, { 7_500_000 + ($0 - 15_000_000) * 0.15 }),
                (100_000_000, { 12_000_000 + ($0 - 45_000_000) * 0.05 }),
                (.infinity, { 14_750_000 + ($0 - 100_000_000) * 0.02 }),
            ]))
        }
        func earnedCredit(tax: Double, gross g: Double) -> Double {
            let credit = tax <= 1_300_000 ? tax * 0.55 : 715_000 + (tax - 1_300_000) * 0.3
            let limit = piecewise(g, [
                (33_000_000, { _ in 740_000 }),
                (70_000_000, { max(660_000, 740_000 - ($0 - 33_000_000) * 0.008) }),
                (120_000_000, { max(500_000, 660_000 - ($0 - 70_000_000) * 0.5) }),
                (.infinity, { max(200_000, 500_000 - ($0 - 120_000_000) * 0.5) }),
            ])
            return min(credit, limit)
        }

        return .init(
            region: "KR", currency: "KRW", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [
                    .init(name: pension.name, value: local("4.75% · 기준소득월액 ≤ 6,370,000(1~6월) · 6,590,000(7~12월)")),
                    .init(name: health.name, value: local("3.595% · 월 ≤ 4,591,740")),
                    .init(name: "장기요양보험", value: local("건강보험료 × 13.14%")),
                    employment.row,
                ]),
                Basis("근로소득세",
                      [.init(name: "근로소득공제", value: local("70% ~ 2% · ≤ 20,000,000")),
                       .init(name: "기본공제(본인)", value: num(personal)),
                       .init(name: "연금 · 건강 · 고용보험료 공제", value: "100%")] + scale.rows
                      + [.init(name: "근로소득세액공제", value: local("55% / 30% · ≤ 740,000")),
                         .init(name: "표준세액공제(보험료 공제 대신, 유리할 때)", value: num(standardCredit))]),
                Basis("지방소득세", ("소득세", "× 10%")),
            ],
            excluded: [.bonus, .family, .personal, .pension],
            sources: [
                Source("국세청 — 근로소득공제", "https://www.nts.go.kr/nts/cm/cntnts/cntntsView.do?mi=6435&cntntsId=7871"),
                Source("국세청 — 세율", "https://www.nts.go.kr/nts/cm/cntnts/cntntsView.do?mi=2227&cntntsId=7667"),
                Source("국세청 — 근로소득세액공제", "https://www.nts.go.kr/nts/cm/cntnts/cntntsView.do?cntntsId=7875"),
                Source("국민연금공단 — 보험료율 · 기준소득월액", "https://www.nps.or.kr/pnsinfo/ntpsklg/getOHAF0038M0.do"),
                Source("국민건강보험공단 — 2026년 보험료율", "https://www.nhis.or.kr/renewal_popup/poster/20260204_poster_longdesc_1.html"),
            ],
            lines: { g in
                let np = pension.amount(g), hi = health.amount(g), care = hi * careRatio, ei = employment.amount(g)
                let income = g - earnedDeduction(g) - personal - np
                func settled(_ taxable: Double, credit: Double) -> Double {
                    let tax = scale.tax(max(0, taxable))
                    return max(0, tax - earnedCredit(tax: tax, gross: g) - credit)
                }
                // 보험료 특별소득공제와 표준세액공제 13만원은 함께 받을 수 없다 — 세금이 적은 쪽.
                let tax = min(settled(income - hi - care - ei, credit: 0), settled(income, credit: standardCredit))
                return [pension.line(g), health.line(g), Line(name: "장기요양보험", amount: care), employment.line(g),
                        Line(name: "근로소득세", amount: tax), Line(name: "지방소득세", amount: tax * 0.1)]
            })
    }()

    /// 일본 2026(令和8年分) — 協会けんぽ 도쿄, 40세 미만. 住民税는 같은 해 소득으로 어림한다.
    /// 공표된 手取り 표(도쿄 · 독신 · 상여 없음)와 연수입 600만 엔에서 100엔 안쪽으로 맞는다.
    /// 標準報酬月額 등급으로 끊지 않고 연수입에 요율을 곱하므로 다른 연수입에서는 0.5% 안쪽으로 다를 수 있다.
    static let japan: Country = {
        let pension = Levy("厚生年金", 0.0915, upTo: 650_000 * 12)
        let health = Levy("健康保険 (協会けんぽ 東京) + 子ども・子育て支援金", 0.04925 + 0.00115, upTo: 1_390_000 * 12)
        let employment = Levy("雇用保険", 0.005)
        let scale = Brackets((1_950_000, 0.05), (3_300_000, 0.10), (6_950_000, 0.20), (9_000_000, 0.23),
                             (18_000_000, 0.33), (40_000_000, 0.40), (.infinity, 0.45))

        func salaryDeduction(_ g: Double) -> Double {
            piecewise(g, [
                (2_200_000, { min($0, 740_000) }),
                (3_600_000, { $0 * 0.3 + 80_000 }),
                (6_600_000, { $0 * 0.2 + 440_000 }),
                (8_500_000, { $0 * 0.1 + 1_100_000 }),
                (.infinity, { _ in 1_950_000 }),
            ])
        }
        func basicDeduction(_ income: Double) -> Double {
            piecewise(income, [
                (4_890_000, { _ in 1_040_000 }), (6_550_000, { _ in 670_000 }), (23_500_000, { _ in 620_000 }),
                (24_000_000, { _ in 480_000 }), (24_500_000, { _ in 320_000 }), (25_000_000, { _ in 160_000 }),
            ])
        }
        func residentBasic(_ income: Double) -> Double {
            piecewise(income, [(24_000_000, { _ in 430_000 }), (24_500_000, { _ in 290_000 }), (25_000_000, { _ in 150_000 })])
        }
        func thousands(_ v: Double) -> Double { (max(0, v) / 1_000).rounded(.down) * 1_000 }

        return .init(
            region: "JP", currency: "JPY", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [pension.row, health.row, employment.row]),
                Basis(local("所得税 + 復興特別所得税 (2.1%)"),
                      [.init(name: "給与所得控除", value: local("740,000 – 1,950,000")),
                       .init(name: "基礎控除", value: local("1,040,000 / 670,000 / 620,000")),
                       .init(name: "社会保険料控除", value: "100%")] + scale.rows),
                Basis("住民税",
                      ("所得割", "10%"), ("基礎控除", local("430,000")), ("調整控除", local("≤ 2,500")),
                      ("均等割 + 森林環境税", local("5,000"))),
            ],
            excluded: [.age, .bonus, .family, .personal, .pension],
            sources: [
                Source("国税庁 — 令和8年分 基礎控除・給与所得控除の見直し", "https://www.nta.go.jp/publication/pamph/gensen/nencho2026/pdf/102.pdf"),
                Source("国税庁 — 所得税の税率", "https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/2260.htm"),
                Source("協会けんぽ — 令和8年度 保険料率", "https://www.kyoukaikenpo.or.jp/about/business/insurance_rate/rate_prefectures/r08"),
                Source("日本年金機構 — 厚生年金保険料額表", "https://www.nenkin.go.jp/service/kounen/hokenryo/ryogaku/ryogakuhyo/20200825.html"),
                Source("厚生労働省 — 令和8年度 雇用保険料率", "https://www.mhlw.go.jp/content/001692566.pdf"),
                Source("総務省 — 個人住民税", "https://www.soumu.go.jp/main_sosiki/jichi_zeisei/czaisei/czaisei_seido/150790_06.html"),
            ],
            lines: { g in
                let social = pension.amount(g) + health.amount(g) + employment.amount(g)
                let income = g - salaryDeduction(g)
                let taxable = thousands(income - social - basicDeduction(income))
                let incomeTax = (scale.tax(taxable) * 1.021 / 100).rounded(.down) * 100
                // 住民税: 과세소득 10% − 調整控除(독신 · 인적공제 차이 5만엔) + 균등할.
                let local = thousands(income - social - residentBasic(income))
                let adjust = local <= 2_000_000 ? min(50_000, local) * 0.05 : max(2_500, (50_000 - (local - 2_000_000)) * 0.05)
                let resident = local > 0 ? ((local * 0.10 - adjust) / 100).rounded(.down) * 100 + 5_000 : 0
                return [pension.line(g), health.line(g), employment.line(g),
                        Line(name: "所得税", amount: incomeTax), Line(name: "住民税", amount: resident)]
            })
    }()
}

// MARK: - 노르웨이 · 폴란드 · 체코

extension TakeHome {
    /// 노르웨이 2026 — Skatteetaten 공식 skattekalkulator 와 50만 · 75만 · 120만 크로네에서 1크로네까지 맞는다.
    static let norway: Country = {
        let insuranceRate = 0.076, insuranceFloor = 99_650.0
        let minsteRate = 0.46, minsteMax = 95_700.0, personfradrag = 114_540.0, flat = 0.22
        let trinn = Brackets((226_100, 0), (318_300, 0.017), (725_050, 0.04), (980_100, 0.137),
                             (1_467_200, 0.168), (.infinity, 0.178))
        return .init(
            region: "NO", currency: "NOK", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"),
                      ("Trygdeavgift", "\(pct(insuranceRate)) · > \(num(insuranceFloor)) (max. 25%)")),
                Basis("Skatt på alminnelig inntekt",
                      ("Minstefradrag", "\(pct(minsteRate)) · ≤ \(num(minsteMax))"),
                      ("Personfradrag", num(personfradrag)),
                      ("Skattesats", pct(flat))),
                Basis("Trinnskatt", trinn.rows),
            ],
            excluded: [.family, .personal, .pension],
            sources: [
                Source("Skatteetaten — Trinnskatt", "https://www.skatteetaten.no/satser/trinnskatt/"),
                Source("Skatteetaten — Minstefradrag", "https://www.skatteetaten.no/satser/minstefradrag/"),
                Source("Skatteetaten — Personfradrag", "https://www.skatteetaten.no/satser/personfradrag/"),
                Source("Skatteetaten — Trygdeavgift", "https://www.skatteetaten.no/satser/trygdeavgift/"),
                Source("Skatteetaten — Skattekalkulator", "https://skattekalkulator.formueinntekt.skatt.skatteetaten.no/"),
            ],
            lines: { g in
                let general = max(0, g - min(minsteMax, g * minsteRate) - personfradrag) * flat
                let insurance = max(0, min(g * insuranceRate, (g - insuranceFloor) * 0.25))
                return [Line(name: "Trygdeavgift", amount: insurance),
                        Line(name: "Skatt på alminnelig inntekt", amount: general),
                        Line(name: "Trinnskatt", amount: trinn.tax(g))]
            })
    }()

    /// 폴란드 2026 — umowa o pracę, KUP 250 zł/월, PPK 없음.
    /// 급여 계산기(2026)와 7.2만 · 12만 · 24만 즈워티에서 10즈워티 안쪽으로 맞는다.
    static let poland: Country = {
        let cap = 282_600.0
        let emerytalne = Levy("Ubezpieczenie emerytalne", 0.0976, upTo: cap)
        let rentowe = Levy("Ubezpieczenie rentowe", 0.015, upTo: cap)
        let chorobowe = Levy("Ubezpieczenie chorobowe", 0.0245)
        let healthRate = 0.09, costs = 3_000.0, reduction = 3_600.0
        let scale = Brackets((120_000, 0.12), (.infinity, 0.32))
        return .init(
            region: "PL", currency: "PLN", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [
                    emerytalne.row, rentowe.row, chorobowe.row,
                    .init(name: "Ubezpieczenie zdrowotne", value: "\(pct(healthRate)) × (brutto − ZUS)"),
                ]),
                Basis("PIT",
                      [.init(name: "Koszty uzyskania przychodu", value: num(costs)),
                       .init(name: "Kwota zmniejszająca podatek", value: num(reduction))] + scale.rows),
            ],
            excluded: [.pension, .family, .personal, .age],
            sources: [
                Source("ZUS — Wysokość składek na ubezpieczenia społeczne", "https://www.zus.pl/baza-wiedzy/skladki-wskazniki-odsetki/skladki/wysokosc-skladek-na-ubezpieczenia-spoleczne"),
                Source("podatki.gov.pl — Dochody z pracy", "https://www.podatki.gov.pl/podatki-osobiste/pit/informacje-podstawowe/co-jest-opodatkowane/dochody-z-pracy"),
            ],
            lines: { g in
                let social = emerytalne.amount(g) + rentowe.amount(g) + chorobowe.amount(g)
                let base = max(0, g - social - costs).rounded()
                return [emerytalne.line(g), rentowe.line(g), chorobowe.line(g),
                        Line(name: "Ubezpieczenie zdrowotne", amount: (g - social) * healthRate),
                        Line(name: "PIT", amount: max(0, scale.tax(base) - reduction).rounded())]
            })
    }()

    /// 체코 2026 — 급여 계산기(2026)와 월 4만 · 6만 코루나에서 맞는다. 고소득 구간(23%)은 법정 식 그대로.
    static let czechia: Country = {
        let social = Levy("Sociální pojištění", 0.071, upTo: 2_350_416)
        let health = Levy("Zdravotní pojištění", 0.045)
        let scale = Brackets((1_762_812, 0.15), (.infinity, 0.23))
        let credit = 30_840.0
        return .init(
            region: "CZ", currency: "CZK", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [social.row, health.row]),
                Basis("Daň z příjmů", scale.rows + [.init(name: "Sleva na poplatníka", value: num(credit))]),
            ],
            excluded: [.family, .personal, .pension],
            sources: [
                Source("ČSSZ — Přehled nejdůležitějších údajů 2026", "https://www.cssz.gov.cz/web/cz/-/prehled-nejdulezitejsich-udaju-pro-socialni-zabezpeceni-v-roce-2026"),
                Source("MPSV — Sociální pojištění", "https://mpsv.gov.cz/web/cz/socialni-pojisteni"),
                Source("Finanční správa", "https://financnisprava.gov.cz"),
            ],
            lines: { g in
                [social.line(g), health.line(g), Line(name: "Daň z příjmů", amount: max(0, scale.tax(g) - credit))]
            })
    }()
}

// MARK: - 미국 · 캐나다 · 영국 · 호주

extension TakeHome {
    /// 미국 2026 — 연방세와 FICA 만. 주세 · 지방세는 넣지 않는다(사는 주에 따라 0~13%).
    /// IRS Pub 15-T 2026 연간 원천징수표로 6만 · 10만 · 20만 달러를 계산한 값과 같다.
    static let unitedStates: Country = {
        let socialSecurity = Levy("Social Security", 0.062, upTo: 184_500)
        let medicare = Levy("Medicare", 0.0145)
        let medicareExtra = Levy("Additional Medicare", 0.009, over: 200_000)
        let standardDeduction = 16_100.0
        let rates = Brackets((12_400, 0.10), (50_400, 0.12), (105_700, 0.22), (201_775, 0.24),
                             (256_225, 0.32), (640_600, 0.35), (.infinity, 0.37))
        return .init(
            region: "US", currency: "USD", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [socialSecurity.row, medicare.row, medicareExtra.row]),
                Basis("Federal income tax (single)",
                      [.init(name: "Standard deduction", value: num(standardDeduction))] + rates.rows),
            ],
            excluded: [.regional, .pension, .family, .personal],
            caveat: .stateTax,
            sources: [
                Source("IRS — Tax inflation adjustments for tax year 2026", "https://www.irs.gov/newsroom/irs-releases-tax-inflation-adjustments-for-tax-year-2026-including-amendments-from-the-one-big-beautiful-bill"),
                Source("IRS — Topic no. 751, Social Security and Medicare", "https://www.irs.gov/taxtopics/tc751"),
                Source("IRS — Publication 15-T", "https://www.irs.gov/publications/p15t"),
            ],
            lines: { g in
                [socialSecurity.line(g),
                 Line(name: medicare.name, amount: medicare.amount(g) + medicareExtra.amount(g)),
                 Line(name: "Federal income tax", amount: rates.tax(max(0, g - standardDeduction)))]
            })
    }()

    /// 캐나다 2026 — 연방세와 CPP · EI 만(퀘벡 밖). 주세는 넣지 않는다.
    /// CRA 급여 공제 계산기(PDOC)와 6만 달러에서 같고, 10만 · 18만은 같은 식의 연간 계산이다.
    static let canada: Country = {
        let cpp = Levy("CPP", 0.0595, over: 3_500, upTo: 74_600)
        let cpp2 = Levy("CPP2", 0.04, over: 74_600, upTo: 85_000)
        let ei = Levy("EI", 0.0163, upTo: 68_900)
        let rates = Brackets((58_523, 0.14), (117_045, 0.205), (181_440, 0.26), (258_482, 0.29), (.infinity, 0.33))
        let personalMax = 16_452.0, personalMin = 14_829.0, employmentAmount = 1_501.0
        func personalAmount(_ income: Double) -> Double {
            personalMax - (personalMax - personalMin) * min(1, max(0, (income - 181_440) / (258_482 - 181_440)))
        }
        return .init(
            region: "CA", currency: "CAD", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [cpp.row, cpp2.row, ei.row]),
                Basis("Federal income tax",
                      rates.rows + [
                        .init(name: "Basic personal amount", value: "\(num(personalMin)) – \(num(personalMax)) × 14%"),
                        .init(name: "Canada employment amount", value: "\(num(employmentAmount)) × 14%"),
                        .init(name: "CPP + EI credit", value: "14%"),
                      ]),
            ],
            excluded: [.regional, .pension, .family, .personal],
            caveat: .stateTax,
            sources: [
                Source("CRA — Federal tax rates and brackets", "https://www.canada.ca/en/revenue-agency/services/tax/individuals/tax-rates-brackets/current-year.html"),
                Source("CRA — CPP contribution rates, maximums and exemptions", "https://www.canada.ca/en/revenue-agency/services/tax/businesses/topics/payroll/payroll-deductions-contributions/canada-pension-plan-cpp/cpp-contribution-rates-maximums-exemptions.html"),
                Source("CRA — EI premium rates and maximums", "https://www.canada.ca/en/revenue-agency/services/tax/businesses/topics/payroll/payroll-deductions-contributions/employment-insurance-ei/ei-premium-rates-maximums.html"),
                Source("CRA — Payroll Deductions Online Calculator", "https://www.canada.ca/en/revenue-agency/services/e-services/digital-services-businesses/payroll-deductions-online-calculator.html"),
            ],
            lines: { g in
                // CPP 5.95% 가운데 4.95% 몫은 세액공제, 1% 몫과 CPP2 는 소득공제.
                let base = cpp.amount(g), second = cpp2.amount(g), insurance = ei.amount(g)
                let taxable = g - base / 5.95 - second
                let credits = personalAmount(taxable) + min(employmentAmount, g) + base * 4.95 / 5.95 + insurance
                return [cpp.line(g), cpp2.line(g), ei.line(g),
                        Line(name: "Federal income tax", amount: max(0, rates.tax(taxable) - credits * 0.14))]
            })
    }()

    /// 영국 2026/27 — 잉글랜드 · 웨일스 · 북아일랜드 세율.
    /// HMRC "Estimate your Income Tax" 와 3만 · 6만 · 12만 파운드에서 4파운드 안쪽으로 맞는다.
    static let unitedKingdom: Country = {
        let allowance = 12_570.0, taperFrom = 100_000.0
        let ni = Levy("National Insurance", 0.08, over: 12_570, upTo: 50_270)
        let niUpper = Levy("National Insurance", 0.02, over: 50_270)
        let rates = Brackets((37_700, 0.20), (125_140, 0.40), (.infinity, 0.45))
        return .init(
            region: "GB", currency: "GBP", year: "2026/27",
            basis: [
                Basis(String(localized: "사회보험료"), [ni.row, niUpper.row]),
                Basis("Income Tax",
                      [.init(name: "Personal Allowance", value: "\(num(allowance)) (−50% > \(num(taperFrom)))")] + rates.rows),
            ],
            excluded: [.pension, .family, .personal],
            sources: [
                Source("GOV.UK — Rates and thresholds for employers 2026 to 2027", "https://www.gov.uk/guidance/rates-and-thresholds-for-employers-2026-to-2027"),
                Source("GOV.UK — Income Tax rates and Personal Allowances", "https://www.gov.uk/income-tax-rates"),
                Source("GOV.UK — Estimate your Income Tax", "https://www.gov.uk/estimate-income-tax"),
            ],
            lines: { g in
                let personal = max(0, allowance - max(0, g - taperFrom) / 2)
                return [Line(name: ni.name, amount: ni.amount(g) + niUpper.amount(g)),
                        Line(name: "Income Tax", amount: rates.tax(max(0, g - personal)))]
            })
    }()

    /// 호주 2026–27 — 근로자 표준공제 1,000달러 포함. Medicare 저소득 문턱은 게시된 가장 최근 값(2025–26).
    /// 정부 Moneysmart 계산기(표준공제 · LITO 미반영)와 6만 · 10만 · 20만 달러에서 1% 안쪽으로 맞는다.
    static let australia: Country = {
        let standardDeduction = 1_000.0
        let rates = Brackets((18_200, 0), (45_000, 0.15), (135_000, 0.30), (190_000, 0.37), (.infinity, 0.45))
        let levyRate = 0.02, levyFrom = 28_011.0, levyFull = 35_013.0
        func lowIncomeOffset(_ x: Double) -> Double {
            piecewise(x, [(37_500, { _ in 700 }), (45_000, { 700 - 0.05 * ($0 - 37_500) }),
                          (66_667, { 325 - 0.015 * ($0 - 45_000) })])
        }
        return .init(
            region: "AU", currency: "AUD", year: "2026–27",
            basis: [
                Basis("Medicare levy",
                      ("> \(num(levyFull))", pct(levyRate)),
                      ("\(num(levyFrom)) – \(num(levyFull))", "10% × (income − \(num(levyFrom)))")),
                Basis("Income tax (resident)",
                      [.init(name: "Standard deduction", value: num(standardDeduction))] + rates.rows
                      + [.init(name: "Low income tax offset", value: local("≤ 700 (< 66,667)"))]),
            ],
            excluded: [.pension, .family, .personal],
            sources: [
                Source("ATO — Tax rates: Australian residents", "https://www.ato.gov.au/tax-rates-and-codes/tax-rates-australian-residents"),
                Source("ATO — Medicare levy reduction for low-income earners", "https://www.ato.gov.au/individuals-and-families/medicare-and-private-health-insurance/medicare-levy/medicare-levy-reduction/medicare-levy-reduction-for-low-income-earners"),
                Source("ATO — Low income tax offset", "https://www.ato.gov.au/individuals-and-families/income-deductions-offsets-and-records/tax-offsets/tax-offsets-a-m/low-income-tax-offset"),
                Source("ATO — Standard deduction for work-related expenses", "https://www.ato.gov.au/individuals-and-families/income-deductions-offsets-and-records/deductions-you-can-claim/work-related-deductions/standard-deduction-for-work-related-expenses"),
            ],
            lines: { g in
                let taxable = max(0, g - standardDeduction)
                let levy = taxable <= levyFrom ? 0 : min(taxable * levyRate, (taxable - levyFrom) * 0.10)
                return [Line(name: "Medicare levy", amount: levy),
                        Line(name: "Income tax", amount: max(0, rates.tax(taxable) - lowIncomeOffset(taxable)))]
            })
    }()
}

// MARK: - 그리스 · 튀르키예 · 러시아

extension TakeHome {
    /// 그리스 2026 — 30세 초과, 자녀 없음(Ν. 5246/2025 의 새 세율표). 급여는 14번 나눠 받는다고 본다(보험료 상한이 지급 횟수마다 붙는다).
    /// 노동부의 2026 최저임금 예시(월 920유로 × 14)와 1유로 안쪽, 언론에 실린 2025 → 2026 세후 증가액 두 사례와 같다.
    static let greece: Country = {
        let efka = Levy("Εισφορές e-ΕΦΚΑ", 0.1337, upTo: 7_761.94 * 14)
        let scale = Brackets((10_000, 0.09), (20_000, 0.20), (30_000, 0.26), (40_000, 0.34), (60_000, 0.39), (.infinity, 0.44))
        let credit = 777.0, creditFrom = 12_000.0
        return .init(
            region: "GR", currency: "EUR", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [efka.row]),
                Basis("Φόρος εισοδήματος", scale.rows + [
                    .init(name: "Μείωση φόρου", value: "\(num(credit)) (−20 / \(num(1_000)) > \(num(creditFrom)))"),
                ]),
            ],
            excluded: [.age, .family, .personal, .pension],
            sources: [
                Source("ΑΑΔΕ — Ο 3068/18-11-2025 (Ν. 5246/2025)", "https://www.aade.gr/egkyklioi-kai-apofaseis/o-3068-18-11-2025"),
                Source("e-ΕΦΚΑ — Εγκύκλιος 5/2026", "https://www.taxheaven.gr/circulars/52016/egkyklios-e-efka-5-2026"),
                Source("PwC Tax Summaries — Greece", "https://taxsummaries.pwc.com/greece/individual/taxes-on-personal-income"),
            ],
            lines: { g in
                let taxable = g - efka.amount(g)
                let reduction = max(0, credit - 20 * max(0, taxable - creditFrom) / 1_000)
                return [efka.line(g), Line(name: "Φόρος εισοδήματος", amount: max(0, scale.tax(taxable) - reduction))]
            })
    }()

    /// 튀르키예 2026 — 같은 월급을 열두 번 받는 경우의 한 해 합계. 최저임금 몫의 소득세 · 인지세는 면제.
    /// 공표된 2026 brütten nete 표(월 3.3만 · 5만 · 7.5만 · 10만 리라)의 열두 달 합과 1리라 안쪽으로 맞는다.
    static let turkey: Country = {
        let minimumWage = 33_030.0 * 12
        let ceiling = 297_270.0 * 12
        let sgk = Levy("SGK işçi payı", 0.14, upTo: ceiling)
        let unemployment = Levy("İşsizlik sigortası işçi payı", 0.01, upTo: ceiling)
        let scale = Brackets((190_000, 0.15), (400_000, 0.20), (1_500_000, 0.27), (5_300_000, 0.35), (.infinity, 0.40))
        let stampRate = 0.00759
        // 최저임금 근로자가 한 해 동안 낼 소득세 — 누구나 이만큼 면제된다.
        let exemptTax = scale.tax(minimumWage * 0.85)
        return .init(
            region: "TR", currency: "TRY", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [sgk.row, unemployment.row]),
                Basis("Gelir vergisi (ücret)", scale.rows + [
                    .init(name: "Asgari ücret istisnası", value: "− \(num(exemptTax))"),
                ]),
                Basis("Damga vergisi", ("> \(num(minimumWage))", pct(stampRate))),
            ],
            excluded: [.family, .personal, .pension, .bonus],
            sources: [
                Source("Resmî Gazete — Gelir Vergisi Genel Tebliği (2026 tarifesi)", "https://www.alomaliye.com/?p=176555"),
                Source("SGK Genelgesi 2026/2", "https://www.alomaliye.com/2026/01/08/sgk-genelgesi-2026-2/"),
                Source("EY — 2026 gelir vergisi tarifesi", "https://www.ey.com/tr_tr/services/tax/sosyal-guvenlikte-gundem/sirkuler/2026/sirkuler-no-1"),
            ],
            lines: { g in
                let social = sgk.amount(g) + unemployment.amount(g)
                return [sgk.line(g), unemployment.line(g),
                        Line(name: "Gelir vergisi", amount: max(0, scale.tax(g - social) - exemptTax)),
                        Line(name: "Damga vergisi", amount: max(0, g - minimumWage) * stampRate)]
            })
    }()

    /// 러시아 2026 — НДФЛ 누진세율만. 근로자가 급여에서 내는 사회보험료는 없다(모두 회사 부담).
    /// 연방세무청 세율표의 식 그대로이고, 공표된 예시(연 300만 · 350만 루블)와 같다.
    static let russia: Country = {
        let scale = Brackets((2_400_000, 0.13), (5_000_000, 0.15), (20_000_000, 0.18), (50_000_000, 0.20), (.infinity, 0.22))
        return .init(
            region: "RU", currency: "RUB", year: "2026",
            basis: [Basis("НДФЛ (ст. 224 НК РФ)", scale.rows)],
            excluded: [.regional, .family, .personal],
            sources: [
                Source("ФНС России — Налоговые ставки по НДФЛ", "https://www.nalog.gov.ru/html/sites/www.rn54.nalog.ru/deklar/stavki_NDFL_2025.pdf"),
                Source("ФНС России — Прогрессивная шкала НДФЛ", "https://www.nalog.gov.ru/rn05/news/activities_fts/16606654/"),
            ],
            lines: { g in [Line(name: "НДФЛ", amount: scale.tax(g).rounded())] })
    }()
}

// MARK: - 브라질 · 멕시코

extension TakeHome {
    /// 브라질 2026 — 연봉을 열두 달로 나눈 월급의 원천징수(INSS · IRRF) 합계. 13번째 월급은 따로 보지 않는다.
    /// 공표된 2026 salário líquido 표(월 3,000 · 6,500 · 15,000헤알)와 1센타부까지 맞는다.
    static let brazil: Country = {
        let inss = Brackets((1_621.00 * 12, 0.075), (2_902.84 * 12, 0.09), (4_354.27 * 12, 0.12), (8_475.55 * 12, 0.14), (.infinity, 0))
        let simplified = 607.20 * 12
        let irrf = Brackets((2_428.80 * 12, 0), (2_826.65 * 12, 0.075), (3_751.05 * 12, 0.15), (4_664.68 * 12, 0.225), (.infinity, 0.275))
        // Lei 15.270/2025 — 월 5,000헤알까지는 세금 0, 7,350헤알까지는 줄여 준다.
        let exemptUpTo = 5_000.0 * 12, reducedUpTo = 7_350.0 * 12
        return .init(
            region: "BR", currency: "BRL", year: "2026",
            basis: [
                Basis("INSS", Array(inss.rows.dropLast())),
                Basis("IRRF", [.init(name: "Desconto simplificado", value: num(simplified))] + irrf.rows + [
                    .init(name: "Redução (Lei 15.270/2025) ≤ \(num(exemptUpTo))", value: "100%"),
                    .init(name: "\(num(exemptUpTo)) – \(num(reducedUpTo))", value: local("11,743.44 − 13.3145%")),
                ]),
            ],
            excluded: [.bonus, .family, .personal, .pension],
            sources: [
                Source("Receita Federal — Tabelas 2026", "https://www.gov.br/receitafederal/pt-br/assuntos/meu-imposto-de-renda/tabelas/2026"),
                Source("Portaria Interministerial MPS/MF nº 13/2026 — Tabela do INSS", "https://documentacao.senior.com.br/exigenciaslegais/noticias/trabalhista-previdenciaria/2026/2026-01-12-trabalhista-portaria-interministerial-mps-mf-n-13-nova-tabela-de-contribuicao-do-inss-para-2026/"),
            ],
            lines: { g in
                let social = inss.tax(g)
                var tax = irrf.tax(g - max(social, simplified))
                if g <= exemptUpTo { tax = 0 }
                else if g <= reducedUpTo { tax = max(0, tax - (11_743.44 - 0.133145 * g)) }
                return [Line(name: "INSS", amount: social), Line(name: "IRRF", amount: tax)]
            })
    }()

    /// 멕시코 2026 — ISR(Anexo 8 RMF 2026 세율표)과 IMSS 근로자 몫. 보험료 기준은 급여 그대로(통합 계수 없음).
    /// 공표된 2026 sueldo neto 계산(월 2만 페소)과 같고, 통합 계수 1.0493 을 쓰는 표(월 1.5만 · 4만 · 10만)와 0.2% 안쪽.
    static let mexico: Country = {
        let uma = 3_566.22 * 12
        let cap = 25 * uma, excessFrom = 3 * uma
        let imss = Levy("IMSS (prestaciones en dinero, pensionados, invalidez y vida, cesantía y vejez)", 0.02375, upTo: cap)
        let imssExcess = Levy("IMSS (enfermedad y maternidad, excedente de 3 UMA)", 0.004, over: excessFrom, upTo: cap)
        let scale = Brackets((10_135.11, 0.0192), (86_022.11, 0.064), (151_176.19, 0.1088), (175_735.66, 0.16),
                             (210_403.69, 0.1792), (424_353.97, 0.2136), (668_840.14, 0.2352), (1_276_925.98, 0.30),
                             (1_702_567.97, 0.32), (5_107_703.92, 0.34), (.infinity, 0.35))
        let subsidy = 535.65 * 12, subsidyUpTo = 11_492.66 * 12
        return .init(
            region: "MX", currency: "MXN", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [imss.row, imssExcess.row]),
                Basis("ISR (artículo 152 LISR)", scale.rows + [
                    .init(name: "Subsidio para el empleo ≤ \(num(subsidyUpTo))", value: "− \(num(subsidy))"),
                ]),
            ],
            excluded: [.bonus, .family, .personal, .pension],
            sources: [
                Source("SAT — Anexo 8 de la RMF 2026", "https://www.sat.gob.mx/minisitio/NormatividadRMFyRGCE/documentos2026/rmf/anexos/Anexo-8-RMF-2026_DOF-28122025.pdf"),
                Source("INEGI — UMA 2026", "https://www.inegi.org.mx/contenidos/saladeprensa/boletines/2026/uma/uma2026.pdf"),
                Source("Cuotas IMSS 2026", "https://www.elcontribuyente.mx/indicadores/cuotas-imss/"),
            ],
            lines: { g in
                [Line(name: "IMSS", amount: imss.amount(g) + imssExcess.amount(g)),
                 Line(name: "ISR", amount: max(0, scale.tax(g) - (g <= subsidyUpTo ? subsidy : 0)))]
            })
    }()
}

// MARK: - 태국 · 베트남 · 인도네시아

extension TakeHome {
    /// 태국 2026(พ.ศ. 2569) — 사회보장기금 상한이 월 17,500바트로 오른 해.
    /// 은행이 공표한 2569년 세금표(월 3만 · 8만 · 10만 바트)와 같다.
    static let thailand: Country = {
        let fund = Levy("กองทุนประกันสังคม", 0.05, upTo: 17_500 * 12)
        let expenseRate = 0.5, expenseMax = 100_000.0, allowance = 60_000.0
        let scale = Brackets((150_000, 0), (300_000, 0.05), (500_000, 0.10), (750_000, 0.15), (1_000_000, 0.20),
                             (2_000_000, 0.25), (5_000_000, 0.30), (.infinity, 0.35))
        return .init(
            region: "TH", currency: "THB", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [fund.row]),
                Basis("ภาษีเงินได้บุคคลธรรมดา",
                      [.init(name: "ค่าใช้จ่าย", value: "\(pct(expenseRate)) · ≤ \(num(expenseMax))"),
                       .init(name: "ค่าลดหย่อนส่วนตัว", value: num(allowance)),
                       .init(name: "เงินสมทบกองทุนประกันสังคม", value: "100%")] + scale.rows),
            ],
            excluded: [.pension, .family, .personal],
            sources: [
                Source("กรมสรรพากร — อัตราภาษีเงินได้บุคคลธรรมดา", "https://www.rd.go.th/59670.html"),
                Source("กรมสรรพากร — การหักค่าใช้จ่าย", "https://www.rd.go.th/556.html"),
                Source("กรมสรรพากร — การหักลดหย่อน", "https://www.rd.go.th/557.html"),
                Source("KPMG — Social Security wage ceiling 2026", "https://kpmg.com/th/en/insights/2026/01/th-tax-news-flash-issue-157.html"),
            ],
            lines: { g in
                let taxable = g - min(expenseMax, g * expenseRate) - allowance - fund.amount(g)
                return [fund.line(g), Line(name: "ภาษีเงินได้บุคคลธรรมดา", amount: scale.tax(max(0, taxable)))]
            })
    }()

    /// 베트남 2026 — 새 소득세법(109/2025/QH15)의 5단계 세율과 본인 공제 월 1,550만 동, 1지역(Vùng I).
    /// 보험료 상한은 7월에 기본급(lương cơ sở)이 오르며 바뀐다 — 여섯 달씩 더한 한 해 상한.
    /// 급여 계산기(2026 · 1지역)와 월 1,500만 · 3,000만 · 4,000만 · 1억 동에서 같다.
    static let vietnam: Country = {
        let baseCap = (2_340_000.0 + 2_530_000) * 20 * 6
        let social = Levy("BHXH", 0.08, upTo: baseCap)
        let health = Levy("BHYT", 0.015, upTo: baseCap)
        let unemployment = Levy("BHTN (Vùng I)", 0.01, upTo: 5_310_000 * 20 * 12)
        let personal = 15_500_000.0 * 12
        let scale = Brackets((120_000_000, 0.05), (360_000_000, 0.10), (720_000_000, 0.20), (1_200_000_000, 0.30), (.infinity, 0.35))
        return .init(
            region: "VN", currency: "VND", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [social.row, health.row, unemployment.row]),
                Basis("Thuế thu nhập cá nhân",
                      [.init(name: "Giảm trừ gia cảnh (bản thân)", value: num(personal)),
                       .init(name: "BHXH · BHYT · BHTN", value: "100%")] + scale.rows),
            ],
            excluded: [.regional, .family, .personal, .bonus],
            sources: [
                Source("Luật Thuế thu nhập cá nhân số 109/2025/QH15", "https://cms.luatvietnam.vn/uploaded/Others/2025/12/30/Luat-109-2025-QH15_3012143156.pdf"),
                Source("Cổng Thông tin Chính phủ — Biểu thuế lũy tiến từng phần", "https://xaydungchinhsach.chinhphu.vn/chi-tiet-bieu-thue-thu-nhap-ca-nhan-luy-tien-tung-phan-119260327091407544.htm"),
                Source("Báo Chính phủ — Thời điểm áp dụng biểu thuế mới", "https://baochinhphu.vn/thoi-diem-ap-dung-bieu-thue-thu-nhap-ca-nhan-moi-102260324150030818.htm"),
                Source("Nhân Dân — Mức đóng BHXH, BHYT theo lương cơ sở mới", "https://nhandan.vn/ocop/cac-muc-dong-huong-bao-hiem-xa-hoi-bao-hiem-y-te-dieu-chinh-theo-luong-co-so-moi-tu-172026-post963727.html"),
            ],
            lines: { g in
                let insurance = social.amount(g) + health.amount(g) + unemployment.amount(g)
                return [social.line(g), health.line(g), unemployment.line(g),
                        Line(name: "Thuế thu nhập cá nhân", amount: scale.tax(max(0, g - insurance - personal)))]
            })
    }()

    /// 인도네시아 2026 — PPh 21 연간 계산(PMK 168/2023), TK/0. JP 임금 상한은 3월에 바뀐다(두 달 + 열 달).
    /// PMK 168/2023 의 공식 계산 예와 세액이 같고, 급여 계산 표(월 800만 · 2,000만 루피아)와 0.1% 안쪽으로 맞는다.
    static let indonesia: Country = {
        let health = Levy("BPJS Kesehatan", 0.01, upTo: 12_000_000 * 12)
        let jht = Levy("JHT", 0.02)
        let jp = Levy("JP", 0.01, upTo: 10_547_400 * 2 + 11_086_300 * 10)
        let costRate = 0.05, costMax = 6_000_000.0, ptkp = 54_000_000.0
        let scale = Brackets((60_000_000, 0.05), (250_000_000, 0.15), (500_000_000, 0.25), (5_000_000_000, 0.30), (.infinity, 0.35))
        return .init(
            region: "ID", currency: "IDR", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [health.row, jht.row, jp.row]),
                Basis("PPh 21",
                      [.init(name: "Biaya jabatan", value: "\(pct(costRate)) · ≤ \(num(costMax))"),
                       .init(name: "Iuran JHT + JP", value: "100%"),
                       .init(name: "PTKP (TK/0)", value: num(ptkp))] + scale.rows),
            ],
            excluded: [.bonus, .family, .personal, .pension],
            sources: [
                Source("Kementerian Keuangan — PMK 168/2023", "https://jdih.kemenkeu.go.id/api/download/e60a82e0-b218-40f5-9d18-b924aa1e11ce/2023pmkeuangan168.pdf"),
                Source("BPJS Ketenagakerjaan — Besaran iuran", "https://www.bpjsketenagakerjaan.go.id/artikel/18913/artikel-berapa-besaran-iuran-jht,-jkk,-jkm,-jp-dan-jkp.bpjs"),
                Source("Batas upah Jaminan Pensiun 2026", "https://www.legal500.com/intelligence/indonesia/employment-and-hr/socialization-of-pension-wage-limit-regulations-for-the-year-2026-indonesia"),
            ],
            lines: { g in
                let taxable = g - min(costMax, g * costRate) - jht.amount(g) - jp.amount(g) - ptkp
                return [health.line(g), jht.line(g), jp.line(g),
                        Line(name: "PPh 21", amount: scale.tax((max(0, taxable) / 1_000).rounded(.down) * 1_000))]
            })
    }()
}

// MARK: - 스웨덴 · 덴마크 · 핀란드 (지방세는 전국 평균)

extension TakeHome {
    /// 스웨덴 2026 — 66세 미만. 지방세는 SCB 가 공표한 전국 평균(kommun + region 32.38%), 교회세 없음.
    /// 같은 식에 표 번호의 세율을 넣으면 Skatteverket 2026 월 세액표(32 · 33 · 34, kolumn 1)의 481줄이 1크로나 안쪽으로 나온다.
    static let sweden: Country = {
        let pbb = 59_200.0, ibb = 83_400.0
        let municipal = 0.3238, burial = 0.00292, stateFrom = 643_000.0, stateRate = 0.20
        let pensionRate = 0.07, pensionCap = 8.07 * ibb
        let serviceRate = 0.01, serviceCap = 1.42 * ibb

        func grundavdrag(_ x: Double) -> Double {
            let raw = piecewise(x, [
                (0.99 * pbb, { _ in 0.423 * pbb }),
                (2.72 * pbb, { 0.423 * pbb + 0.20 * ($0 - 0.99 * pbb) }),
                (3.11 * pbb, { _ in 0.77 * pbb }),
                (7.88 * pbb, { 0.77 * pbb - 0.10 * ($0 - 3.11 * pbb) }),
                (.infinity, { _ in 0.293 * pbb }),
            ])
            return min(x, ((raw - 0.000_001) / 100).rounded(.up) * 100)
        }
        // Jobbskatteavdrag 의 밑수 — 여기서 grundavdrag 를 빼고 지방세율을 곱한다.
        func workBase(_ x: Double) -> Double {
            piecewise(x, [
                (0.91 * pbb, { $0 }),
                (3.24 * pbb, { 0.91 * pbb + 0.3874 * ($0 - 0.91 * pbb) }),
                (8.08 * pbb, { 1.813 * pbb + 0.251 * ($0 - 3.24 * pbb) }),
                (.infinity, { _ in 3.027 * pbb }),
            ])
        }

        return .init(
            region: "SE", currency: "SEK", year: "2026",
            basis: [
                Basis("Kommunal inkomstskatt",
                      ("Genomsnittlig skattesats (kommun + region)", pct(municipal)),
                      ("Grundavdrag", "\(num(0.293 * pbb)) – \(num(0.77 * pbb))"),
                      ("Jobbskatteavdrag", "≤ (\(num(3.027 * pbb)) − grundavdrag) × \(pct(municipal))"),
                      ("Skattereduktion för förvärvsinkomst", local("≤ 1,500"))),
                Basis("Statlig inkomstskatt", ("> \(num(stateFrom))", pct(stateRate))),
                Basis("Avgifter",
                      ("Allmän pensionsavgift (skattereduktion 100%)", "\(pct(pensionRate)) · ≤ \(num(pensionCap))"),
                      ("Begravningsavgift", pct(burial)),
                      ("Public service-avgift", "\(pct(serviceRate)) · ≤ \(num(serviceCap * serviceRate))")),
            ],
            excluded: [.municipality, .church, .age, .personal, .pension],
            caveat: .localAverage,
            sources: [
                Source("Skatteverket — Belopp och procent, inkomstår 2026", "https://www.skatteverket.se/privat/skatter/beloppochprocent/2026.4.1522bf3f19aea8075ba89.html"),
                Source("Skatteverket — Teknisk beskrivning SKV 433 (2026)", "https://skatteverket.se/download/18.1522bf3f19aea8075ba55c/1766385913260/teknisk-beskrivning-skv-433-2026-utgava-36.pdf"),
                Source("SCB — Kommunalskatterna 2026", "https://www.scb.se/hitta-statistik/statistik-efter-amne/offentlig-ekonomi/finanser-for-den-kommunala-sektorn/kommunalskatterna/"),
                Source("Begravningsavgiften 2026", "https://www.svenskakyrkan.se/gbs/nyheter/begravningsavgiften-for-2026-faststalld"),
            ],
            lines: { g in
                let income = (g / 100).rounded(.down) * 100
                let allowance = grundavdrag(income)
                let taxable = income - allowance
                let state = taxable - stateFrom >= 200 ? stateRate * (taxable - stateFrom) : 0
                var local = (taxable * municipal).rounded(.down)
                // Pensionsavgift 는 100크로나 단위(정확히 50 은 내림)이고, 그만큼 세금에서 돌려받는다.
                let fee = income < 0.423 * pbb ? 0 : ((pensionRate * min(income, pensionCap) - 0.000_001) / 100).rounded() * 100
                let feeCredit = min(fee, state + local)
                local -= min(feeCredit, local)
                local -= min(local, (max(0, workBase(income) - allowance) * municipal).rounded(.down))
                local -= min(local, min(1_500, (max(0, taxable - 40_000) * 0.0075).rounded(.down)))
                return [Line(name: "Kommunal inkomstskatt", amount: local),
                        Line(name: "Statlig inkomstskatt", amount: state - max(0, feeCredit - (taxable * municipal).rounded(.down))),
                        Line(name: "Allmän pensionsavgift", amount: fee),
                        Line(name: "Begravningsavgift", amount: (taxable * burial).rounded(.down)),
                        Line(name: "Public service-avgift", amount: (min(taxable, serviceCap) * serviceRate).rounded(.down))]
            })
    }()

    /// 덴마크 2026 — 지방세는 Skatteministeriet 가 공표한 전국 평균(kommuneskat 25.049%), 교회세 · 회사 연금 없음.
    /// PwC 의 2026 계산 예(평균 지방세율 · 교회세 없음)를 같은 식으로 1크로네까지 다시 낼 수 있고,
    /// 급여 계산기(연 45만 크로네 · 평균 지방세 + 교회세)와 0.9% 차이 — 교회세만큼이다.
    static let denmark: Country = {
        let atp = 99.0 * 12, amRate = 0.08
        let allowance = 54_100.0, municipal = 0.25049, bund = 0.1201
        let upper = Brackets((641_200, 0), (777_900, 0.075), (2_592_700, 0.15), (.infinity, 0.20))
        let workRate = 0.1275, workMax = 63_300.0
        let jobRate = 0.045, jobFrom = 235_200.0, jobMax = 3_100.0
        return .init(
            region: "DK", currency: "DKK", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), ("ATP", num(atp)), ("AM-bidrag", pct(amRate))),
                Basis("Kommuneskat",
                      ("Gennemsnitlig kommuneskat", pct(municipal)),
                      ("Beskæftigelsesfradrag", "\(pct(workRate)) · ≤ \(num(workMax))"),
                      ("Jobfradrag", "\(pct(jobRate)) · > \(num(jobFrom)) · ≤ \(num(jobMax))")),
                Basis("Indkomstskat til staten",
                      ("Personfradrag", num(allowance)),
                      ("Bundskat", pct(bund)),
                      (local("Mellemskat > 641,200"), local("7.5%")),
                      (local("Topskat > 777,900"), local("7.5%")),
                      (local("Toptopskat > 2,592,700"), "5%")),
            ],
            excluded: [.municipality, .church, .pension, .personal],
            caveat: .localAverage,
            sources: [
                Source("Skatteministeriet — Personskatteloven, satser 2026", "https://skm.dk/tal-og-metode/satser/satser-og-beloebsgraenser-i-lovgivningen/personskatteloven"),
                Source("Skatteministeriet — Ligningsloven, satser 2026", "https://skm.dk/tal-og-metode/satser/satser-og-beloebsgraenser-i-lovgivningen/ligningsloven"),
                Source("Skatteministeriet — Kommuneskatter, gennemsnitsprocenter", "https://skm.dk/tal-og-metode/satser/statistik-i-kommunerne/kommuneskatter-gennemsnitsprocenter-siden-2007"),
                Source("borger.dk — ATP-satser 2026", "https://www.borger.dk/pension-og-efterloen/atp-livslang-pension-oversigt/atp-bidraget/atp-satser-for-privat-virksomhed"),
            ],
            lines: { g in
                let own = min(atp, g)
                let am = (g - own) * amRate
                let personal = g - own - am
                // 공제의 밑수는 AM-bidrag 밑수에 본인 · 회사 ATP 를 더한 값.
                let base = g + 2 * own
                let taxable = personal - min(workMax, base * workRate) - min(jobMax, max(0, base - jobFrom) * jobRate)
                return [Line(name: "ATP", amount: own), Line(name: "AM-bidrag", amount: am),
                        Line(name: "Kommuneskat", amount: max(0, taxable - allowance) * municipal),
                        Line(name: "Bundskat", amount: max(0, personal - allowance) * bund),
                        Line(name: "Mellemskat + topskat", amount: upper.tax(personal))]
            })
    }()

    /// 핀란드 2026 — 18~64세. 지방세는 Kuntaliitto 가 공표한 평균(7.57%), 교회세 없음.
    /// 같은 식에 평균 교회세 1.38% 를 더하면 Veronmaksajat 의 "Palkansaajan veroprosentit 2026" 표 17줄이 1유로 안쪽으로 나온다.
    static let finland: Country = {
        let tyel = Levy("Työeläkemaksu (TyEL)", 0.073)
        let unemployment = Levy("Työttömyysvakuutusmaksu", 0.0089)
        let dailyRate = 0.0088, dailyFrom = 17_255.0
        let municipal = 0.0757, medical = 0.011
        let state = Brackets((22_000, 0.1264), (32_600, 0.19), (40_100, 0.3025), (52_100, 0.3325), (.infinity, 0.375))
        let expenses = 750.0, basicMax = 4_265.0
        return .init(
            region: "FI", currency: "EUR", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [
                    tyel.row, unemployment.row,
                    .init(name: "Sairausvakuutuksen päivärahamaksu", value: "\(pct(dailyRate)) · ≥ \(num(dailyFrom))"),
                    .init(name: "Sairaanhoitomaksu", value: pct(medical)),
                ]),
                Basis("Valtion tulovero",
                      [.init(name: "Tulonhankkimisvähennys", value: num(expenses)),
                       .init(name: "Perusvähennys", value: "≤ \(num(basicMax))")] + state.rows
                      + [.init(name: "Työtulovähennys", value: local("18% · 3,119 – 3,430"))]),
                Basis("Kunnallisvero", ("Keskimääräinen tuloveroprosentti", pct(municipal))),
                Basis("Yleisradiovero", (local("> 15,150"), local("2.5% · ≤ 160"))),
            ],
            excluded: [.municipality, .church, .age, .family, .personal],
            caveat: .localAverage,
            sources: [
                Source("Verohallinto — Ennakonpidätyksen laskentaperusteet 2026", "https://www.vero.fi/syventavat-vero-ohjeet/paatokset/47363/verohallinnon-paatos-ennakonpidatysprosenttien-laskentaperusteista-palkkatuloa-varten-ja-ennakonkannossa-maarattavan-ennakkoveron-laskentaperusteista-vuodelle-2026/"),
                Source("Verohallinto — Sosiaalivakuutusmaksut 2026", "https://www.vero.fi/yritykset-ja-yhteisot/verot-ja-maksut/yritys_tyonantajana/sosiaalivakuutusmaksut/"),
                Source("Kuntaliitto — Kuntien veroprosentit", "https://www.kuntaliitto.fi/talous/verotus/kuntien-veroprosentit"),
                Source("Veronmaksajat — Palkansaajan veroprosentit 2026", "https://www.veronmaksajat.fi/tutkimus-ja-tilastot/tuloverot/palkansaajan-veroprosentit/"),
            ],
            lines: { g in
                let daily = g >= dailyFrom ? g * dailyRate : 0
                let pure = g - min(expenses, g)
                let after = max(0, pure - tyel.amount(g) - unemployment.amount(g) - daily)
                let taxable = after - min(after, max(0, basicMax - 0.18 * max(0, after - basicMax)))
                // Työtulovähennys 는 국세에서 먼저 빼고, 남으면 지방세와 sairaanhoitomaksu 에서 같은 비율로 뺀다.
                let credit = max(0, min(0.18 * g, 3_430) - 0.02 * max(0, min(pure, 50_550) - 35_000))
                let stateTax = state.tax(taxable)
                let local = taxable * (municipal + medical)
                let kept = local > 0 ? 1 - min(max(0, credit - stateTax), local) / local : 1
                return [tyel.line(g), unemployment.line(g),
                        Line(name: "Sairausvakuutuksen päivärahamaksu", amount: daily),
                        Line(name: "Valtion tulovero", amount: max(0, stateTax - credit)),
                        Line(name: "Kunnallisvero", amount: taxable * municipal * kept),
                        Line(name: "Sairaanhoitomaksu", amount: taxable * medical * kept),
                        Line(name: "Yleisradiovero", amount: min(160, max(0, pure - 15_150) * 0.025))]
            })
    }()
}

// MARK: - 대만 · 중국 · 인도

extension TakeHome {
    /// 대만 — 2026년(115年度) 소득. 勞退 6% 는 회사 부담이라 없다. 보험료는 投保 등급 대신 급여에 요율을 곱한다(등급표와 0.25% 안쪽).
    /// 세금 식은 재정부 공식 試算(114年度 값으로 8개 연봉)과 1달러까지 같고, 115年度 공제액은 재정부 공고 · 면세 예시와 맞는다.
    /// 보험료는 2026-01-01 勞保 · 健保 부담금액표와 맞는다. 세후 전체를 견줄 공식 계산기는 없다.
    static let taiwan: Country = {
        let labor = Levy("勞工保險 + 就業保險", 0.125 * 0.2, upTo: 45_800 * 12)
        let health = Levy("全民健康保險", 0.0517 * 0.3, upTo: 313_000 * 12)
        let exemption = 101_000.0, standard = 136_000.0, salaryDeduction = 227_000.0
        let scale = Brackets((610_000, 0.05), (1_380_000, 0.12), (2_770_000, 0.20), (5_190_000, 0.30), (.infinity, 0.40))
        return .init(
            region: "TW", currency: "TWD", year: "2026",
            basis: [
                Basis(String(localized: "사회보험료"), [labor.row, health.row]),
                Basis("綜合所得稅",
                      [.init(name: "免稅額", value: num(exemption)),
                       .init(name: "標準扣除額", value: num(standard)),
                       .init(name: "薪資所得特別扣除額", value: num(salaryDeduction))] + scale.rows),
            ],
            excluded: [.bonus, .family, .personal, .pension],
            sources: [
                Source("財政部 — 115年度綜合所得稅免稅額、扣除額及課稅級距", "https://www.mof.gov.tw/singlehtml/384fb3077bb349ea973e7fc6f13b6974?cntId=34b463dc8f1b49f29d440d92a6fd5139"),
                Source("財政部稅務入口網 — 綜合所得稅試算", "https://www.etax.nat.gov.tw/etwmain/etw158w/15"),
                Source("衛生福利部中央健康保險署 — 保險費負擔金額表", "https://www.nhi.gov.tw/ch/dl-93508-d686c1e5bad442a08382e5eb648ae512-1.pdf"),
                Source("勞動部 — 勞工保險投保薪資分級表", "https://www.mol.gov.tw/1607/1632/1640/86680/"),
            ],
            lines: { g in
                // 보험료는 표준공제를 쓰면 따로 공제되지 않는다.
                let taxable = max(0, g - min(g, salaryDeduction) - standard - exemption)
                return [labor.line(g), health.line(g), Line(name: "綜合所得稅", amount: scale.tax(taxable))]
            })
    }()

    /// 중국 2026 — 상하이 기준(도시마다 사회보험 요율 · 상한이 다르다). 住房公积金은 7% 로 본다(회사가 5~7% 에서 정한다).
    /// 납부 기준 상한은 7월에 바뀐다(37,302 → 37,731위안) — 여섯 달씩 더한 한 해 상한.
    /// 요율 · 상한 · 세율표는 상하이 人社局 · 公积金 · 国家税务总局 자료이고, 월 1만 · 2만 위안은 급여 계산기 식과 같다.
    /// 상한을 넘는 급여(월 5만 위안)는 견줄 계산기를 찾지 못해 공식 상한으로 계산한 값이다.
    static let china: Country = {
        let cap = (37_302.0 + 37_731) * 6
        let pension = Levy("养老保险", 0.08, upTo: cap)
        let medical = Levy("医疗保险", 0.02, upTo: cap)
        let unemployment = Levy("失业保险", 0.005, upTo: cap)
        let housing = Levy("住房公积金", 0.07, upTo: cap)
        let standard = 60_000.0
        let scale = Brackets((36_000, 0.03), (144_000, 0.10), (300_000, 0.20), (420_000, 0.25),
                             (660_000, 0.30), (960_000, 0.35), (.infinity, 0.45))
        return .init(
            region: "CN", currency: "CNY", year: "2026",
            basis: [
                Basis("\(String(localized: "사회보험료")) (上海)", [pension.row, medical.row, unemployment.row, housing.row]),
                Basis("个人所得税 (综合所得)",
                      [.init(name: "基本减除费用", value: num(standard)),
                       .init(name: "专项扣除 (三险一金)", value: "100%")] + scale.rows),
            ],
            excluded: [.regional, .family, .personal, .pension, .bonus],
            caveat: .shanghai,
            sources: [
                Source("上海市人力资源和社会保障局 — 2026年度社会保险缴费基数", "https://rsj.sh.gov.cn/tgsgg_17341/20260818/t0035_1443203.html"),
                Source("上海市人力资源和社会保障局 — 社会保险缴费比例", "https://rsj.sh.gov.cn/tdjjf_17554/20200828/t0035_1393484.html"),
                Source("上海市住房公积金管理委员会 — 沪公积金管委会〔2026〕3号", "https://www.shanghai.gov.cn/gwk/affairs/content/0064@f3d788ec72e9404ebcbf3d27fda98435"),
                Source("国家税务总局 — 个人所得税预扣率表", "https://fgk.chinatax.gov.cn/zcfgk/c100015/c5200946/content.html"),
            ],
            lines: { g in
                let levies = [pension, medical, unemployment, housing]
                let taxable = g - standard - levies.reduce(0) { $0 + $1.amount(g) }
                return levies.map { $0.line(g) } + [Line(name: "个人所得税", amount: scale.tax(max(0, taxable)))]
            })
    }()

    /// 인도 — 2026-27 과세연도, 신 세제(new regime)의 소득세만. EPF 와 주별 professional tax 는 넣지 않는다
    /// (EPF 는 기본급의 12% 인데 기본급이 연봉의 얼마인지는 회사마다 다르다).
    /// CBDT 의 세액표(환급 한계 구간 포함)와 같고, 공표된 계산 예(연 10 · 15 · 20 · 40 · 50 · 60 lakh)와 1루피까지 같다.
    static let india: Country = {
        let standard = 75_000.0, rebateUpTo = 1_200_000.0, cess = 0.04
        let slabs = Brackets((400_000, 0), (800_000, 0.05), (1_200_000, 0.10), (1_600_000, 0.15),
                             (2_000_000, 0.20), (2_400_000, 0.25), (.infinity, 0.30))
        let surcharges: [(over: Double, rate: Double)] = [(5_000_000, 0.10), (10_000_000, 0.15), (20_000_000, 0.25)]

        // 문턱을 막 넘은 소득은 넘은 금액보다 세금이 더 늘지 않게 한다(marginal relief).
        func tax(_ x: Double) -> Double {
            guard x > rebateUpTo else { return 0 }
            var total = min(slabs.tax(x), x - rebateUpTo)
            var below = 0.0
            for s in surcharges where x > s.over {
                total = min(slabs.tax(x) * (1 + s.rate), slabs.tax(s.over) * (1 + below) + (x - s.over))
                below = s.rate
            }
            return total * (1 + cess)
        }

        return .init(
            region: "IN", currency: "INR", year: "2026–27",
            basis: [
                Basis("Income tax (new regime)",
                      [.init(name: "Standard deduction", value: num(standard))] + slabs.rows
                      + [.init(name: "Rebate (section 87A)", value: "100% ≤ \(num(rebateUpTo))")]
                      + surcharges.map { .init(name: "Surcharge > \(num($0.over))", value: pct($0.rate)) }
                      + [.init(name: "Health and education cess", value: pct(cess))]),
            ],
            excluded: [.pension, .regional, .family, .personal],
            sources: [
                Source("Income Tax Department — Salaried individuals", "https://www.incometax.gov.in/iec/foportal/help/individual/return-applicable-1"),
                Source("Income Tax Department — Income-tax Act, 2025", "https://www.incometaxindia.gov.in/w/section-156-88"),
                Source("Finance Bill 2026 — Memorandum", "https://www.indiabudget.gov.in/doc/memo.pdf"),
            ],
            lines: { g in [Line(name: "Income tax + cess", amount: tax(max(0, g - standard)))] })
    }()
}

// MARK: - 아랍에미리트 · 사우디아라비아

extension TakeHome {
    /// 아랍에미리트 2026 — 근로소득세가 없다. 외국인 근로자 기준이라 떼는 것이 없다(민간 근로자의 97% 이상이 외국인).
    /// 자국민은 GPSSA 연금 기여를 낸다 — 근거 표에 요율만 보인다. 실업보험(ILOE)은 급여에서 떼지 않고 본인이 따로 든다.
    static let unitedArabEmirates: Country = .init(
        region: "AE", currency: "AED", year: "2026",
        basis: [
            Basis("Income tax", ("Employment income", "0%")),
            Basis("GPSSA (UAE nationals)",
                  ("Federal Decree-Law 57 of 2023", local("11% · ≤ 70,000 / month")),
                  ("Federal Law 7 of 1999", local("5% · ≤ 50,000 / month"))),
            Basis("ILOE (unemployment insurance)", ("Paid by the worker", "60 – 120 / year + VAT")),
        ],
        excluded: [],
        caveat: .expatriate,
        sources: [
            Source("UAE Government — Taxation", "https://u.ae/en/information-and-services/finance-and-investment/taxation"),
            Source("GPSSA — Distribution of contributions", "https://gpssa.gov.ae/pages/en/help/faq/what-distribution-contributions-due-insured-individuals"),
            Source("Federal Decree-Law 57 of 2023", "https://uaelegislation.gov.ae/en/legislations/2254"),
            Source("ILOE", "https://iloe.ae/"),
        ],
        lines: { _ in [] })

    /// 사우디아라비아 2026 — 근로소득세가 없다. 외국인 근로자 기준이라 떼는 것이 없다(민간 근로자의 약 80% 가 외국인).
    /// 자국민은 GOSI 를 낸다(기본급 + 주거수당의 9.75%, 2024년 7월 뒤 처음 가입했으면 2026년은 10.25% → 7월부터 10.75%) — 근거 표에 요율만 보인다.
    /// 급여 계산기의 예(외국인 · 자국민 9.75%)와 같다.
    static let saudiArabia: Country = .init(
        region: "SA", currency: "SAR", year: "2026",
        basis: [
            Basis("Income tax", ("Employment income", "0%")),
            Basis("GOSI (Saudi nationals)",
                  ("Annuities + SANED", local("9.75% · ≤ 45,000 / month")),
                  ("First registered after 3 July 2024", local("10.25% → 10.75% (July 2026)"))),
        ],
        excluded: [],
        caveat: .expatriate,
        sources: [
            Source("GOSI — Contribution rates", "https://awareness.gosi.gov.sa/businessJourney.html"),
            Source("GOSI — Gradual increase of contributions", "https://awareness.gosi.gov.sa/pdf/Contributions.pdf"),
            Source("Social Insurance Law", "https://misa.gov.sa/app/uploads/2025/07/Social-Insurance-Law.pdf"),
            Source("PwC Tax Summaries — Saudi Arabia", "https://taxsummaries.pwc.com/saudi-arabia/individual/taxes-on-personal-income"),
        ],
        lines: { _ in [] })
}
