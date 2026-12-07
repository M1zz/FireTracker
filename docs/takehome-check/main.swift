import Foundation
struct Currency { let code: String; static var current = Currency(code: "KRW") }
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
        case regional, family, personal, pension, church, bonus, age

        var text: String {
            switch self {
            case .regional: return String(localized: "주 · 지방 정부가 따로 걷는 소득세")
            case .family:   return String(localized: "배우자 · 자녀 · 부양가족 공제")
            case .personal: return String(localized: "의료비 · 기부금 · 주택 같은 개인별 공제")
            case .pension:  return String(localized: "회사 연금 · 개인연금에 넣는 돈")
            case .church:   return String(localized: "교회세")
            case .bonus:    return String(localized: "상여금 · 비과세 수당")
            case .age:      return String(localized: "나이에 따라 달라지는 요율")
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

    /// 세금 기준 나라. 고른 나라 → 기기 지역 → 그 통화의 대표 나라(목록의 첫 나라) 순서로 찾고,
    /// 그 통화의 나라가 목록에 없으면 nil(세금 계산 안 함).
    static func country(saved: String) -> Country? {
        guard saved != off else { return nil }
        let same = choices
        return same.first { $0.region == saved }
            ?? same.first { $0.region == Locale.current.region?.identifier }
            ?? same.first
    }

    // MARK: 함께 쓰는 조각

    /// 수 — 근거 표에 적는 꼴.
    static func num(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...2))) }
    static func pct(_ r: Double) -> String { (r * 100).formatted(.number.precision(.fractionLength(0...3))) + "%" }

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
    static let all: [Country] = [
        korea, unitedStates, unitedKingdom, japan,
        germany, france, italy, spain, netherlands,
        singapore, hongKong, canada, australia, norway, poland, czechia,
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
                      ("Vorsorgepauschale", "RV 9.3% · KV 8.45% · PV 2.4%"),
                      ("\(num(allowance)) – 69,878", "14% – 42%"),
                      ("69,879 – 277,825", "42%"),
                      ("> 277,825", "45%")),
                Basis("Solidaritätszuschlag", ("> \(num(soliFree)) Einkommensteuer", "5.5% (max. 11.9%)")),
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
                    .init(name: "CSG + CRDS", value: "\(pct(csgDeductible + csgRest)) × 98.25%"),
                ]),
                Basis("Impôt sur le revenu (revenus 2025, 1 part)",
                      [.init(name: "Déduction forfaitaire", value: "10% (509 – 14,555)")] + scale.rows
                      + [.init(name: "Décote", value: "897 − 45.25%")]),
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
                      ("≤ 11,965", "8.324%"),
                      ("11,965 – 25,845", "996 + 31.009%"),
                      ("25,845 – 45,592", "5,300 + 1.95%"),
                      ("45,592 – 132,920", "5,685 − 6.51%")),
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
                       .init(name: "Reducción por rendimientos del trabajo", value: "≤ 7,302 (< 19,747.50)"),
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
                    .init(name: "Detrazione per lavoro dipendente", value: "≤ 1,955 (< 50,000)"),
                    .init(name: "Ulteriore detrazione (cuneo fiscale)", value: "≤ 1,000 (20,000 – 40,000)"),
                    .init(name: "Somma integrativa (cuneo fiscale)", value: "7.1% / 5.3% / 4.8% (≤ 20,000)"),
                    .init(name: "Trattamento integrativo", value: "1,200 (≤ 15,000)"),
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
                      + [.init(name: "Standard rate (max.)", value: "15% / 16% (> 5,000,000)")]),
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
                    .init(name: pension.name, value: "4.75% · 기준소득월액 ≤ 6,370,000(1~6월) · 6,590,000(7~12월)"),
                    .init(name: health.name, value: "3.595% · 월 ≤ 4,591,740"),
                    .init(name: "장기요양보험", value: "건강보험료 × 13.14%"),
                    employment.row,
                ]),
                Basis("근로소득세",
                      [.init(name: "근로소득공제", value: "70% ~ 2% · ≤ 20,000,000"),
                       .init(name: "기본공제(본인)", value: num(personal)),
                       .init(name: "연금 · 건강 · 고용보험료 공제", value: "100%")] + scale.rows
                      + [.init(name: "근로소득세액공제", value: "55% / 30% · ≤ 740,000"),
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
                Basis("所得税 + 復興特別所得税 (2.1%)",
                      [.init(name: "給与所得控除", value: "740,000 – 1,950,000"),
                       .init(name: "基礎控除", value: "1,040,000 / 670,000 / 620,000"),
                       .init(name: "社会保険料控除", value: "100%")] + scale.rows),
                Basis("住民税",
                      ("所得割", "10%"), ("基礎控除", "430,000"), ("調整控除", "≤ 2,500"),
                      ("均等割 + 森林環境税", "5,000")),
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
                      + [.init(name: "Low income tax offset", value: "≤ 700 (< 66,667)")]),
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

// 대조: (나라, 세전, 기대 세후, 출처)
func check(_ c: TakeHome.Country, _ gross: Double, _ expect: Double) {
    let b = c.breakdown(gross)
    let diff = (b.net - expect) / expect * 100
    let parts = b.lines.map { "\($0.name)=\(Int($0.amount.rounded()))" }.joined(separator: ", ")
    print(String(format: "%@ %12.0f  net %12.0f  expect %12.0f  %+.2f%%  %@", c.region, gross, b.net, expect, diff, abs(diff) > 2 ? "<<<<<< OVER" : ""), " [\(parts)]")
}
check(TakeHome.germany, 40_000, 26_893.00); check(TakeHome.germany, 70_000, 42_582.87); check(TakeHome.germany, 120_000, 68_543.56)
check(TakeHome.france, 30_000, 22_959.93); check(TakeHome.france, 50_000, 35_369.96); check(TakeHome.france, 100_000, 64_262.84)
check(TakeHome.netherlands, 40_000, 33_714.47); check(TakeHome.netherlands, 70_000, 49_047.16); check(TakeHome.netherlands, 120_000, 71_509.13)
check(TakeHome.spain, 25_000, 19_851.50); check(TakeHome.spain, 40_000, 29_655.00); check(TakeHome.spain, 60_000, 41_436); check(TakeHome.spain, 80_000, 52_843.56)
check(TakeHome.italy, 25_000, 20_875.85); check(TakeHome.italy, 40_000, 28_783.91); check(TakeHome.italy, 80_000, 49_209)
check(TakeHome.singapore, 60_000, 46_960); check(TakeHome.singapore, 100_000, 77_464); check(TakeHome.singapore, 200_000, 163_286)
check(TakeHome.hongKong, 300_000, 277_000); check(TakeHome.hongKong, 600_000, 525_710); check(TakeHome.hongKong, 1_500_000, 1_272_710)

print("KR — 규칙 그대로 계산한 값(비과세 0)과 대조")
check(TakeHome.korea, 30_000_000, 26_554_630); check(TakeHome.korea, 50_000_000, 42_074_270); check(TakeHome.korea, 80_000_000, 64_148_850); check(TakeHome.korea, 120_000_000, 91_806_870); check(TakeHome.korea, 200_000_000, 138_250_950)
print("KR — 급여 계산기(간이세액표 · 식대 비과세 20만)와 대조")
check(TakeHome.korea, 30_000_000, 26_933_088); check(TakeHome.korea, 50_000_000, 42_858_720); check(TakeHome.korea, 80_000_000, 64_404_648); check(TakeHome.korea, 120_000_000, 91_360_128); check(TakeHome.korea, 200_000_000, 135_964_740)
print("KR — 예전 어림")
for (g, r) in [(30_000_000.0, 0.86), (50_000_000, 0.82), (80_000_000, 0.76), (120_000_000, 0.70), (200_000_000, 0.62)] { check(TakeHome.korea, g, g * r) }
check(TakeHome.japan, 4_000_000, 3_168_248); check(TakeHome.japan, 6_000_000, 4_661_928); check(TakeHome.japan, 10_000_000, 7_274_228)
check(TakeHome.norway, 500_000, 389_418); check(TakeHome.norway, 750_000, 552_997); check(TakeHome.norway, 1_200_000, 801_331)
check(TakeHome.poland, 72_000, 53_045.16); check(TakeHome.poland, 120_000, 85_768.68); check(TakeHome.poland, 240_000, 150_744.36)
check(TakeHome.czechia, 480_000, 31_930 * 12); check(TakeHome.czechia, 720_000, 46_610 * 12); check(TakeHome.czechia, 1_800_000, 1_349_064)
check(TakeHome.unitedStates, 60_000, 50_390); check(TakeHome.unitedStates, 100_000, 79_180); check(TakeHome.unitedStates, 200_000, 148_927)
check(TakeHome.canada, 60_000, 50_321.95); check(TakeHome.canada, 100_000, 80_928.88); check(TakeHome.canada, 180_000, 141_128.34)
check(TakeHome.unitedKingdom, 30_000, 25_121.40); check(TakeHome.unitedKingdom, 60_000, 45_361.00); check(TakeHome.unitedKingdom, 120_000, 76_161.00)
check(TakeHome.australia, 60_000, 50_280); check(TakeHome.australia, 100_000, 77_480); check(TakeHome.australia, 200_000, 140_130)
print("all:", TakeHome.all.map(\.region))
// 속도 — 계산기가 한 번 그릴 때 부르는 횟수쯤.
let t0 = Date(); var acc = 0.0
for c in TakeHome.all { for i in 0..<25_000 { acc += c.breakdown(Double(30_000 + i * 7)).net } }
print("25k calls per country, total ms:", Int(Date().timeIntervalSince(t0) * 1000), acc > 0)
// 낮은 · 0 · 아주 높은 연봉에서 세후가 0~세전 사이, 단조 증가인지.
for c in TakeHome.all {
    var prev = -1.0; var ok = true
    for i in 0...4000 { let g = Double(i) * (c.currency == "KRW" ? 250_000 : c.currency == "JPY" ? 25_000 : ["NOK","CZK","HKD","PLN"].contains(c.currency) ? 2_500 : 250)
        let n = c.breakdown(g).net
        if n < prev - 1 || n > g + (c.region == "IT" ? 2_500 : 0.5) || n < 0 { ok = false; print("  !!", c.region, g, n, prev); break }
        prev = n }
    print(c.region, ok ? "monotone ok" : "FAIL")
}
