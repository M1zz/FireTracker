import Foundation
import SwiftData

// Asset class categories tracked in the app. Ordered roughly 현금성 → 투자 →
// 부동산·실물 → 권리·채권 → 기타 → 부채, which is also the picker order.
enum AssetClass: String, Codable, CaseIterable, Identifiable {
    case cash        // 현금·예금 (보통/정기예금, MMF·CMA 등 단기금융 포함)
    case stocks      // 주식
    case fund        // 펀드·ETF
    case bond        // 채권
    case crypto      // 암호화폐
    case pension     // 연금
    case insurance   // 보험 (해지환급금)
    case realEstate  // 부동산
    case jeonse      // 전세보증금 (내가 맡긴 보증금)
    case deposit     // 보증금 (월세·기타 보증금)
    case vehicle     // 자동차
    case valuables   // 귀금속·미술품
    case receivable  // 받을 돈 (대여금·미수금)
    case ip          // 지식재산권·권리금
    case other       // 기타
    case custom      // 직접 입력 (사용자 지정)
    case debt        // 부채 (대출 등) — reduces net worth

    var id: String { rawValue }

    // Korean UI label.
    var label: String {
        switch self {
        case .cash:       return String(localized: "현금·예금")
        case .stocks:     return String(localized: "주식")
        case .fund:       return String(localized: "펀드·ETF")
        case .bond:       return String(localized: "채권")
        case .crypto:     return String(localized: "암호화폐")
        case .pension:    return String(localized: "연금")
        case .insurance:  return String(localized: "보험")
        case .realEstate: return String(localized: "부동산")
        case .jeonse:     return String(localized: "전세보증금")
        case .deposit:    return String(localized: "보증금")
        case .vehicle:    return String(localized: "자동차")
        case .valuables:  return String(localized: "귀금속·미술품")
        case .receivable: return String(localized: "받을 돈")
        case .ip:         return String(localized: "지식재산권")
        case .other:      return String(localized: "기타")
        case .custom:     return String(localized: "직접 입력")
        case .debt:       return String(localized: "부채")
        }
    }

    // True for liabilities — their value subtracts from net worth.
    var isDebt: Bool { self == .debt }

    // Whether a live price/value can be fetched for this class.
    // 펀드·ETF는 ETF처럼 티커/종목코드로 거래되는 경우 주식과 동일하게 조회 가능.
    var supportsAutoPrice: Bool {
        switch self {
        case .crypto, .stocks, .fund, .realEstate: return true
        default: return false
        }
    }

    // 취득가 대비 평가차익(부가가치) 입력이 의미 있는 자산 — 사서 값이 오르내리는 것.
    var tracksCostBasis: Bool {
        switch self {
        case .stocks, .fund, .crypto, .realEstate, .vehicle, .valuables: return true
        default: return false
        }
    }

    // 이 자산이 만들 수 있는 현금흐름 종류(소득 유형 선택지). 빈 배열이면 소득 섹션을
    // 숨긴다. 부동산은 이용형태(월세)로 따로 처리하므로 여기선 빈 배열.
    var incomeKinds: [IncomeKind] {
        switch self {
        case .cash:           return [.none, .interest]
        case .stocks:         return [.none, .dividend]
        case .fund:           return [.none, .dividend, .interest]
        case .bond:           return [.none, .interest]
        case .crypto:         return [.none, .staking]
        case .pension:        return [.pension]
        case .receivable:     return [.none, .interest]
        case .ip:             return [.none, .other]
        case .other, .custom: return [.none, .interest, .dividend, .other]
        default:              return []   // insurance·전세보증금·보증금·자동차·귀금속·부동산·부채
        }
    }

    var symbolName: String {
        switch self {
        case .cash:       return "banknote.fill"
        case .stocks:     return "chart.line.uptrend.xyaxis"
        case .fund:       return "chart.pie.fill"
        case .bond:       return "doc.text.fill"
        case .crypto:     return "bitcoinsign.circle.fill"
        case .pension:    return "shield.lefthalf.filled"
        case .insurance:  return "cross.case.fill"
        case .realEstate: return "building.2.fill"
        case .jeonse:     return "house.fill"
        case .deposit:    return "lock.square.fill"
        case .vehicle:    return "car.fill"
        case .valuables:  return "sparkles"
        case .receivable: return "arrow.down.left.circle.fill"
        case .ip:         return "lightbulb.fill"
        case .other:      return "ellipsis.circle.fill"
        case .custom:     return "square.and.pencil"
        case .debt:       return "creditcard.trianglebadge.exclamationmark"
        }
    }

    // Hex color for the class, used in charts and badges.
    var colorHex: String {
        switch self {
        case .cash:       return "4CAF8E"
        case .stocks:     return "5B8DEF"
        case .fund:       return "5BA3C7"
        case .bond:       return "7E9B5B"
        case .crypto:     return "EF6B5B"
        case .pension:    return "5BC8EF"
        case .insurance:  return "5BC7A3"
        case .realEstate: return "B05BEF"
        case .jeonse:     return "E8A33D"
        case .deposit:    return "C7A15B"
        case .vehicle:    return "8A8F98"
        case .valuables:  return "C75DA0"
        case .receivable: return "B0C75B"
        case .ip:         return "9B7EDE"
        case .other:      return "9AA0A6"
        case .custom:     return "78A1B8"
        case .debt:       return "C75D5D"
        }
    }
}

// A single monthly snapshot of net worth. Holds the aggregate plus the
// itemized asset entries so per-class breakdowns survive over time.
@Model
final class NetWorthSnapshot {
    var date: Date = Date.now
    var note: String = ""
    // Total monthly income recorded for this period (for savings-rate calc).
    var monthlyIncome: Double = 0
    // Total monthly expense recorded for this period.
    var monthlyExpense: Double = 0
    // Net monthly savings (수입 − 지출) entered directly, for when the user
    // doesn't want to split income/expense. Used when both of those are 0.
    var monthlyNetSavings: Double = 0
    // Passive cash flow the catalog produced at the time of this record
    // (월세·배당·이자·연금·스테이킹 합계). Captured so the trend can chart it.
    var monthlyPassiveIncome: Double = 0
    // Spendable (liquid) net worth at the time of this record — the money you
    // could actually use, excluding locked assets (실거주 부동산·전세보증금 등).
    var liquidNetWorth: Double = 0

    // CloudKit 동기화는 관계가 optional 이어야 한다. 읽을 땐 `items` 로 비옵셔널하게 쓴다.
    @Relationship(deleteRule: .cascade, inverse: \AssetEntry.snapshot)
    var entries: [AssetEntry]? = []

    init(date: Date = .now,
         note: String = "",
         monthlyIncome: Double = 0,
         monthlyExpense: Double = 0,
         monthlyNetSavings: Double = 0,
         monthlyPassiveIncome: Double = 0,
         liquidNetWorth: Double = 0,
         entries: [AssetEntry] = []) {
        self.date = date
        self.note = note
        self.monthlyIncome = monthlyIncome
        self.monthlyExpense = monthlyExpense
        self.monthlyNetSavings = monthlyNetSavings
        self.monthlyPassiveIncome = monthlyPassiveIncome
        self.liquidNetWorth = liquidNetWorth
        self.entries = entries
    }

    /// 관계를 비옵셔널로 읽는 길 — CloudKit 때문에 저장 속성은 optional 이다.
    var entryList: [AssetEntry] { entries ?? [] }

    // Sum of all asset entries for this snapshot.
    var netWorth: Double {
        entryList.reduce(0) { $0 + $1.amount }
    }

    // Savings rate for the period: (income - expense) / income.
    var savingsRate: Double {
        guard monthlyIncome > 0 else { return 0 }
        return (monthlyIncome - monthlyExpense) / monthlyIncome
    }

    var monthlySavings: Double {
        if monthlyIncome > 0 || monthlyExpense > 0 {
            return monthlyIncome - monthlyExpense
        }
        return monthlyNetSavings
    }

    // Net worth grouped by asset class.
    func total(for assetClass: AssetClass) -> Double {
        entryList.filter { $0.assetClass == assetClass }
            .reduce(0) { $0 + $1.amount }
    }
}

// The kind of cash flow / yield an asset produces.
enum IncomeKind: String, Codable, CaseIterable, Identifiable {
    case none        // 없음
    case rent        // 월세 (임대료)
    case dividend    // 배당
    case interest    // 이자
    case pension     // 연금 수령
    case staking     // 스테이킹 보상
    case other       // 기타

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none:     return String(localized: "없음")
        case .rent:     return String(localized: "월세(임대료)")
        case .dividend: return String(localized: "배당")
        case .interest: return String(localized: "이자")
        case .pension:  return String(localized: "연금 수령")
        case .staking:  return String(localized: "스테이킹")
        case .other:    return String(localized: "기타 소득")
        }
    }

    // Sensible default income kind for an asset class.
    static func suggested(for ac: AssetClass) -> IncomeKind {
        switch ac {
        case .realEstate:        return .rent
        case .stocks, .fund:     return .dividend
        case .cash, .bond, .receivable: return .interest
        case .pension:           return .pension
        case .crypto:            return .staking
        default:                 return .none
        }
    }

    // Research-based typical annual yield, shown as guidance text (2025 기준).
    var yieldHint: String {
        switch self {
        case .rent:     return String(localized: "서울 아파트 ~2.4%, 오피스텔 ~5%")
        case .dividend: return String(localized: "코스피 ~2%, S&P500 ~1.5%, 고배당 ETF ~4.5%")
        case .interest: return String(localized: "예금 ~3%")
        case .staking:  return String(localized: "ETH 스테이킹 ~3~4%")
        case .pension:  return String(localized: "운용수익률 ~3~5%")
        default:        return ""
        }
    }
}

// How quickly an asset can become spendable cash. The real FIRE question is
// not total net worth but how much you can actually use.
enum Liquidity: String, Codable, CaseIterable, Identifiable {
    case liquid   // 유동 — 현금·주식·코인처럼 단기에 현금화 가능
    case locked   // 묶임 — 실거주 부동산·전세보증금·연금처럼 당장 못 씀

    var id: String { rawValue }

    var label: String {
        switch self {
        case .liquid: return String(localized: "유동 (쓸 수 있음)")
        case .locked: return String(localized: "묶임 (당장 못 씀)")
        }
    }

    var shortLabel: String {
        switch self {
        case .liquid: return String(localized: "유동")
        case .locked: return String(localized: "묶임")
        }
    }

    // Conservative default per class — never overstate spendable money.
    static func suggested(for ac: AssetClass) -> Liquidity {
        switch ac {
        case .cash, .stocks, .fund, .bond, .crypto, .debt:
            return .liquid
        case .realEstate, .jeonse, .deposit, .pension, .insurance,
             .vehicle, .valuables, .receivable, .ip, .other, .custom:
            return .locked
        }
    }
}

// How a real-estate holding is used — drives which inputs (보증금/월세) apply.
enum RealEstateUse: String, Codable, CaseIterable, Identifiable {
    case residence   // 실거주
    case jeonse      // 전세 줌 (보증금만)
    case wolse       // 월세 줌 (월세만)
    case semiJeonse  // 반전세 (보증금 + 월세)

    var id: String { rawValue }

    var label: String {
        switch self {
        case .residence:  return String(localized: "실거주")
        case .jeonse:     return String(localized: "전세 줌")
        case .wolse:      return String(localized: "월세 줌")
        case .semiJeonse: return String(localized: "반전세")
        }
    }

    var icon: String {
        switch self {
        case .residence:  return "house.fill"
        case .jeonse:     return "key.fill"
        case .wolse:      return "wonsign.circle.fill"
        case .semiJeonse: return "key.horizontal.fill"
        }
    }

    var hasDeposit: Bool { self == .jeonse || self == .semiJeonse }
    var hasRent: Bool { self == .wolse || self == .semiJeonse }
}

// A persistent holding in the user's asset catalog ("내 자산 목록").
// The catalog is the source of truth for *what* you own; recording it at a
// point in time produces a NetWorthSnapshot for tracking.
@Model
final class Asset {
    // Stable identity used to stitch this holding's value across snapshots.
    var key: UUID = UUID()
    var name: String = ""
    var assetClassRaw: String = AssetClass.cash.rawValue
    // User-typed category name, used when assetClass == .custom (직접 입력).
    var customLabel: String = ""

    // Current scale of the holding.
    var amount: Double = 0      // current value in KRW (source of truth)
    var quantity: Double = 0    // shares / coins (for auto-priced holdings)

    // Auto-pricing configuration.
    var symbol: String = ""     // coin code / ticker / 종목코드 / 법정동코드
    var currency: String = "KRW" // "KRW" | "USD"
    var autoPriced: Bool = false
    var unitPriceKRW: Double = 0
    var lastPriced: Date?

    // --- Cash flow / yield this asset produces ---
    var incomeKindRaw: String = IncomeKind.none.rawValue
    // Direct monthly cash flow in KRW (월세·배당·이자 등). Takes priority.
    var monthlyIncome: Double = 0
    // Optional annual yield % — derives monthly income from value when no
    // explicit monthlyIncome is set.
    var annualYieldPct: Double = 0
    // Deposit received by leasing the asset out (전세 보증금). A liability that
    // reduces net worth but is cash you can redeploy elsewhere.
    var depositReceived: Double = 0
    // 받은 전세 보증금을 '쓸 수 있는 돈(유동)'으로 볼지 여부. 기본 true(현금 보유).
    // 보증금을 이미 다른 곳에 묶어 썼다면 false로 두어 유동에서 제외한다.
    var depositLiquid: Bool = true

    // Acquisition cost (취득가) — what you paid. Drives the 평가 차익 (capital gain).
    var costBasis: Double = 0

    // For real estate: 실거주 / 전세 / 월세 / 반전세.
    var realEstateUseRaw: String = RealEstateUse.residence.rawValue

    // Whether this holding's value is actually spendable.
    var liquidityRaw: String = Liquidity.liquid.rawValue

    // --- 매도 원칙 (SellWatch 가 지켜본다) ---
    // 살 때 정한 '이 값이면 판다' 1주(개)당 가격, 원. 0 = 안 정함.
    var sellTargetPrice: Double = 0
    // 고점에서 이만큼(%) 빠지면 팔라고 알린다. 0 = 끔.
    var trailingStopPct: Double = 10
    // 갖고 있는 동안 본 가장 높은 1주(개) 값, 원. 0 = 아직 못 봄.
    var peakUnitPrice: Double = 0
    // 하락 알림을 보낸 고점 — 같은 고점으로 두 번 알리지 않는다(새 고점이 나오면 다시 켜짐).
    var stopAlertedPeak: Double = 0
    // 목표가 알림을 보낸 목표가 — 목표가를 바꾸면 다시 켜진다.
    var targetAlertedFor: Double = 0

    // --- 다시 사는 원칙 (다 판 종목 · 아직 안 산 관심 종목) ---
    // 판 뒤 본 가장 낮은 값에서 이만큼(%) 오르면 3분의 1을 사라고 알린다. 0 = 끔.
    var reentryPct: Double = 10
    // 1차 신호 값보다 이만큼(%)씩 더 오를 때마다 나머지 3분의 1씩.
    var reentryStepPct: Double = 5
    // 판 뒤(관심 종목이면 지켜보기 시작한 뒤) 본 가장 낮은 1주(개) 값, 원. 0 = 아직 못 봄.
    var troughUnitPrice: Double = 0
    // 지금까지 알린 단계 0~3 — 0 은 1차를 기다리는 중, 3 이면 세 번 다 알렸다.
    var reentryStage: Int = 0
    // 1차 신호가 난 값 — 2차·3차 기준.
    var reentryBasePrice: Double = 0
    // 마지막 신호 때 보유 수량 — 지금 이보다 많으면 그 몫을 샀다.
    var reentryQtyAtSignal: Double = 0

    var sortOrder: Int = 0
    var createdAt: Date = Date.now

    // 세부 종목 — 카테고리 금액(예: 주식 3,000만원)을 종목별로 쪼개 할당한 내역.
    // 평가액(amount)이 진실의 원천이고, 세부 종목은 그 안의 구성을 보여준다.
    @Relationship(deleteRule: .cascade, inverse: \AssetDetail.asset)
    var details: [AssetDetail]? = []

    // 매매 원장 — 언제 몇 주를 얼마에 사고팔았는지. 기록이 하나라도 있으면
    // 보유 수량(quantity)과 투자 원금(costBasis)은 이 원장을 재생해서 채운다.
    @Relationship(deleteRule: .cascade, inverse: \AssetTrade.asset)
    var trades: [AssetTrade]? = []

    init(name: String = "",
         assetClass: AssetClass = .stocks,
         customLabel: String = "",
         amount: Double = 0,
         quantity: Double = 0,
         symbol: String = "",
         currency: String = "KRW",
         autoPriced: Bool = false,
         unitPriceKRW: Double = 0,
         lastPriced: Date? = nil,
         incomeKind: IncomeKind = .none,
         monthlyIncome: Double = 0,
         annualYieldPct: Double = 0,
         depositReceived: Double = 0,
         depositLiquid: Bool = true,
         costBasis: Double = 0,
         realEstateUse: RealEstateUse = .residence,
         liquidity: Liquidity? = nil,
         sortOrder: Int = 0,
         createdAt: Date = .now) {
        self.key = UUID()
        self.name = name
        self.assetClassRaw = assetClass.rawValue
        self.customLabel = customLabel
        self.amount = amount
        self.quantity = quantity
        self.symbol = symbol
        self.currency = currency
        self.autoPriced = autoPriced
        self.unitPriceKRW = unitPriceKRW
        self.lastPriced = lastPriced
        self.incomeKindRaw = incomeKind.rawValue
        self.monthlyIncome = monthlyIncome
        self.annualYieldPct = annualYieldPct
        self.depositReceived = depositReceived
        self.depositLiquid = depositLiquid
        self.costBasis = costBasis
        self.realEstateUseRaw = realEstateUse.rawValue
        self.liquidityRaw = (liquidity ?? Liquidity.suggested(for: assetClass)).rawValue
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }

    var assetClass: AssetClass {
        get { AssetClass(rawValue: assetClassRaw) ?? .other }
        set { assetClassRaw = newValue.rawValue }
    }

    // Category label for display: the user-typed name for 직접 입력, else the
    // built-in class label.
    var displayClassLabel: String {
        if assetClass == .custom, !customLabel.isEmpty { return customLabel }
        return assetClass.label
    }

    var incomeKind: IncomeKind {
        get { IncomeKind(rawValue: incomeKindRaw) ?? .none }
        set { incomeKindRaw = newValue.rawValue }
    }

    var realEstateUse: RealEstateUse {
        get { RealEstateUse(rawValue: realEstateUseRaw) ?? .residence }
        set { realEstateUseRaw = newValue.rawValue }
    }

    var liquidity: Liquidity {
        get { Liquidity(rawValue: liquidityRaw) ?? .liquid }
        set { liquidityRaw = newValue.rawValue }
    }

    var isDebt: Bool { assetClass == .debt }

    // Net contribution to net worth. Debts subtract. For other assets the full
    // value counts: a 전세 deposit you received is cash you hold, which offsets
    // the obligation to return it, so net worth is unchanged by the deposit.
    var netValue: Double { isDebt ? -amount : amount }

    // The 전세 deposit received is held as liquid cash; the rest of the value is
    // the asset's own equity, liquid only if the asset itself is liquid.
    // e.g. 10억 아파트 + 4.2억 전세(묶임) → 현금 4.2억(유동) + 부동산 5.8억(묶임).
    var depositCash: Double { min(depositReceived, amount) }
    var equityValue: Double { amount - depositCash }

    // Spendable assets. Debt is excluded. Deposit cash is liquid only when the
    // user keeps it marked as spendable (depositLiquid); the remaining equity
    // counts only if the asset itself is liquid.
    var liquidValue: Double {
        if isDebt { return 0 }
        let depositLiquidPart = depositLiquid ? depositCash : 0
        let equityLiquid = liquidity == .liquid ? equityValue : 0
        return depositLiquidPart + equityLiquid
    }

    // Monthly cash flow the asset produces. Debts don't feed income here —
    // they only reduce net worth & spendable money. Their cost is separate.
    var effectiveMonthlyIncome: Double {
        if isDebt { return 0 }
        if monthlyIncome > 0 { return monthlyIncome }
        if annualYieldPct > 0 { return amount * annualYieldPct / 100 / 12 }
        return 0
    }

    var annualIncome: Double { effectiveMonthlyIncome * 12 }

    // Money a debt pulls out every month — 이자/상환. Entered as a direct monthly
    // amount, or derived from an annual interest rate on the balance.
    var monthlyDebtCost: Double {
        guard isDebt else { return 0 }
        if monthlyIncome > 0 { return monthlyIncome }
        if annualYieldPct > 0 { return amount * annualYieldPct / 100 / 12 }
        return 0
    }

    // Capital gain (평가 차익) vs. acquisition cost — value the asset created by
    // appreciating. Zero for debt or when no cost basis is recorded.
    var hasCostBasis: Bool { !isDebt && costBasis > 0 }
    var gain: Double { hasCostBasis ? amount - costBasis : 0 }
    var gainRate: Double { hasCostBasis ? (amount - costBasis) / costBasis : 0 }

    // --- 세부 종목 할당 ---
    /// 관계를 비옵셔널로 읽는 길 — CloudKit 때문에 저장 속성은 optional 이다.
    var detailList: [AssetDetail] { details ?? [] }
    var tradeList: [AssetTrade] { trades ?? [] }
    var sortedDetails: [AssetDetail] { detailList.sorted { $0.sortOrder < $1.sortOrder } }
    // 종목에 할당된 금액 합과, 평가액에서 아직 할당하지 않은 잔액.
    var allocatedAmount: Double { detailList.reduce(0) { $0 + $1.amount } }
    var unallocatedAmount: Double { amount - allocatedAmount }

    // --- 매매 원장 ---
    // 최근 거래가 위로 오게 — 화면 목록용.
    var recentTrades: [AssetTrade] { tradeList.sorted { $0.date > $1.date } }
    var hasTrades: Bool { !tradeList.isEmpty }
    // 원장을 재생한 결과(보유 수량·투자 원금·평단·실현손익).
    var ledger: TradeLedger {
        TradeLedger.replay(tradeList.map(TradeRow.init))
    }
    // 평단 — 원장이 없으면 저장된 수량·원금으로 계산한다.
    var averagePrice: Double {
        if hasTrades { return ledger.avgPrice }
        return quantity > 0 ? costBasis / quantity : 0
    }
}

// 매매 종류. 원장에는 매수/매도 두 가지만 남는다.
enum TradeKind: String, Codable, CaseIterable, Identifiable {
    case buy
    case sell
    var id: String { rawValue }
    var label: String { self == .buy ? String(localized: "매수") : String(localized: "매도") }
}

// 한 번의 매매 — 언제, 몇 주를, 주당 얼마에, 총 얼마어치.
// 수량을 모를 땐 금액만 남겨도 되고(원금은 맞고 평단만 안 나옴), 그 반대는 없다.
@Model
final class AssetTrade {
    var date: Date = Date.now
    var kindRaw: String = TradeKind.buy.rawValue
    var quantity: Double = 0     // 주 / 개
    var unitPrice: Double = 0    // 1주(개)당 단가, 원
    var amount: Double = 0       // 거래 금액(원). 수량·단가를 넣었으면 그 곱.
    var note: String = ""
    var asset: Asset?

    var kind: TradeKind {
        get { TradeKind(rawValue: kindRaw) ?? .buy }
        set { kindRaw = newValue.rawValue }
    }

    init(date: Date = .now, kind: TradeKind = .buy, quantity: Double = 0,
         unitPrice: Double = 0, amount: Double = 0, note: String = "") {
        self.date = date
        self.kindRaw = kind.rawValue
        self.quantity = quantity
        self.unitPrice = unitPrice
        self.amount = amount
        self.note = note
    }
}

// 저장 전 편집 중인 거래까지 같은 방식으로 계산하려고 쓰는 값 타입.
struct TradeRow: Identifiable, Equatable {
    var id = UUID()
    var date: Date = .now
    var kind: TradeKind = .buy
    var quantity: Double = 0
    var amount: Double = 0

    // 주당 단가 — 수량이 없으면 0(금액만 기록한 거래).
    var unitPrice: Double { quantity > 0 ? amount / quantity : 0 }

    init(id: UUID = UUID(), date: Date = .now, kind: TradeKind = .buy,
         quantity: Double = 0, amount: Double = 0) {
        self.id = id
        self.date = date
        self.kind = kind
        self.quantity = quantity
        self.amount = amount
    }

    init(_ trade: AssetTrade) {
        self.init(date: trade.date, kind: trade.kind,
                  quantity: trade.quantity, amount: trade.amount)
    }
}

// 원장을 날짜순으로 재생해 지금 상태를 낸다. 평균단가법 —
// 팔면 그 시점 평단만큼 투자 원금이 빠지고, 판 금액과의 차이가 실현손익이 된다.
struct TradeLedger {
    var quantity: Double = 0
    var costBasis: Double = 0
    var realized: Double = 0

    var avgPrice: Double { quantity > 0 ? costBasis / quantity : 0 }

    static func replay(_ rows: [TradeRow]) -> TradeLedger {
        var l = TradeLedger()
        for r in rows.sorted(by: { $0.date < $1.date }) {
            switch r.kind {
            case .buy:
                l.quantity += r.quantity
                l.costBasis += r.amount
            case .sell:
                // 가진 것보다 많이 팔 수는 없다(오타 방어).
                let sold = min(r.quantity, l.quantity)
                let avg = l.quantity > 0 ? l.costBasis / l.quantity : 0
                l.quantity -= sold
                l.costBasis -= avg * sold
                l.realized += r.amount - avg * sold
            }
        }
        l.quantity = max(0, l.quantity)
        l.costBasis = max(0, l.costBasis)
        return l
    }
}

// 자산 안의 세부 종목 한 줄 — 이름 + 할당 금액. 예) 주식 3,000만원 중
// 삼성전자 1,000만 · 애플 2,000만.
@Model
final class AssetDetail {
    var name: String = ""
    var amount: Double = 0
    var sortOrder: Int = 0
    var asset: Asset?

    init(name: String = "", amount: Double = 0, sortOrder: Int = 0) {
        self.name = name
        self.amount = amount
        self.sortOrder = sortOrder
    }
}

// One asset line item inside a snapshot.
@Model
final class AssetEntry {
    var assetClassRaw: String = AssetClass.cash.rawValue
    var name: String = ""
    var amount: Double = 0
    // Links back to the catalog Asset (Asset.key) for per-asset time series.
    var catalogKey: UUID?

    // --- Auto-pricing metadata (used when the value is fetched live) ---
    // Coin code (BTC), stock ticker/종목코드 (AAPL / 005930), or 법정동코드 5자리.
    var symbol: String = ""
    // Holdings: number of coins or shares. Unused for real estate.
    var quantity: Double = 0
    // "KRW" or "USD". For stocks this also selects the source:
    // KRW → 한국투자증권(KIS), USD → Finnhub + 환율 환산.
    var currency: String = "KRW"
    // When true, `amount` is derived from a live quote (read-only in the editor).
    var autoPriced: Bool = false
    // Last fetched unit price, already converted to KRW (for display).
    var unitPriceKRW: Double = 0
    var lastPriced: Date?

    var snapshot: NetWorthSnapshot?

    init(assetClass: AssetClass,
         name: String = "",
         amount: Double = 0,
         catalogKey: UUID? = nil,
         symbol: String = "",
         quantity: Double = 0,
         currency: String = "KRW",
         autoPriced: Bool = false,
         unitPriceKRW: Double = 0,
         lastPriced: Date? = nil) {
        self.assetClassRaw = assetClass.rawValue
        self.name = name
        self.amount = amount
        self.catalogKey = catalogKey
        self.symbol = symbol
        self.quantity = quantity
        self.currency = currency
        self.autoPriced = autoPriced
        self.unitPriceKRW = unitPriceKRW
        self.lastPriced = lastPriced
    }

    var assetClass: AssetClass {
        get { AssetClass(rawValue: assetClassRaw) ?? .other }
        set { assetClassRaw = newValue.rawValue }
    }
}

// What "FIRE 달성" is measured against.
enum FireGoalType: String, Codable, CaseIterable, Identifiable {
    case assets   // 순자산이 FIRE 목표 금액에 도달
    case income   // 월 패시브 인컴이 원하는 월 지출을 커버
    case both     // 둘 다
    var id: String { rawValue }
    var label: String {
        switch self {
        case .assets: return String(localized: "자산")
        case .income: return String(localized: "패시브 인컴")
        case .both:   return String(localized: "둘 다")
        }
    }
}

// Singleton-style settings driving the FIRE projection math.
@Model
final class FireSettings {
    // Target annual expense in retirement.
    var targetAnnualExpense: Double = 36_000_000
    // Safe withdrawal rate, e.g. 0.04 = 4% rule.
    var safeWithdrawalRate: Double = 0.04
    // Expected real annual return on invested assets.
    var expectedAnnualReturn: Double = 0.05
    // Currency display unit divisor: 10_000 means amounts shown in 만원.
    var displayUnit: Double = 10_000
    // 표기 통화(ISO 코드) — 적어 둔 모든 금액의 단위. 바꿔도 금액은 환산하지 않는다(Currency.swift).
    // 이 칸이 생기기 전부터 쓰던 사람은 기본값 그대로 원화다.
    var currencyCode: String = "KRW"

    // --- Projection (올해 말 예측) ---
    // After-tax monthly take-home (세후 월급).
    var monthlyTakeHome: Double = 0
    // Planned monthly spending used for the savings projection.
    var plannedMonthlyExpense: Double = 0
    // Net monthly savings (수입 − 지출) entered directly. Takes priority over the
    // salary/spending breakdown when set, so the user can skip the split.
    var plannedNetSavings: Double = 0

    // Monthly savings used to project forward.
    var plannedMonthlySavings: Double {
        plannedNetSavings != 0 ? plannedNetSavings : monthlyTakeHome - plannedMonthlyExpense
    }

    // 목표 연간 패시브 인컴(배당·월세·이자 등). 0이면 '은퇴 후 월 생활비'에서 도출.
    // 현재 받는 패시브 인컴이 아니라 '목표'다 — 현재값은 보유 자산에서 계산한다.
    var manualAnnualDividend: Double = 0

    // --- 목표 측정 기준 & 기간(은퇴 시점) ---
    // Whether 달성률 is measured by assets, passive income, or both.
    var fireGoalTypeRaw: String = FireGoalType.both.rawValue
    var fireGoalType: FireGoalType {
        get { FireGoalType(rawValue: fireGoalTypeRaw) ?? .both }
        set { fireGoalTypeRaw = newValue.rawValue }
    }
    // Ages drive the milestone trajectory (이번달·올해·5년·은퇴).
    var currentAge: Int = 0
    var targetRetireAge: Int = 0
    // Months from now until the target retirement age (nil until both ages set).
    var monthsToRetire: Int? {
        guard currentAge > 0, targetRetireAge > currentAge else { return nil }
        return (targetRetireAge - currentAge) * 12
    }
    // 목표 월 패시브 인컴 — 직접 입력한 목표(manualAnnualDividend)가 있으면 그걸,
    // 없으면 '월간 목표 지출'(targetAnnualExpense)에서 도출.
    var incomeGoalMonthly: Double {
        manualAnnualDividend > 0 ? manualAnnualDividend / 12 : targetAnnualExpense / 12
    }

    // --- API credentials for live price lookups (entered in 설정) ---
    // Finnhub token — 미국 주식 시세.
    var finnhubKey: String = ""
    // 한국투자증권 KIS OpenAPI — 국내 주식 시세.
    var kisAppKey: String = ""
    var kisAppSecret: String = ""
    // 한국투자증권 계좌번호(예: 12345678-01) — 잔고를 가져올 때만 쓴다.
    var kisAccount: String = ""
    // 공공데이터포털 서비스키(Decoding) — 국토부 아파트 실거래가.
    var dataGoKey: String = ""

    /// 손대지 않은 기본 생활비(월 300만 원) — 원화 크기. 다른 통화는 `untouchedAnnualExpense`.
    static let defaultAnnualExpense = 36_000_000.0

    init(targetAnnualExpense: Double = FireSettings.defaultAnnualExpense,
         safeWithdrawalRate: Double = 0.04,
         expectedAnnualReturn: Double = 0.05,
         displayUnit: Double = 10_000,
         monthlyTakeHome: Double = 0,
         plannedMonthlyExpense: Double = 0,
         plannedNetSavings: Double = 0,
         manualAnnualDividend: Double = 0,
         finnhubKey: String = "",
         kisAppKey: String = "",
         kisAppSecret: String = "",
         dataGoKey: String = "") {
        self.targetAnnualExpense = targetAnnualExpense
        self.safeWithdrawalRate = safeWithdrawalRate
        self.expectedAnnualReturn = expectedAnnualReturn
        self.displayUnit = displayUnit
        self.monthlyTakeHome = monthlyTakeHome
        self.plannedMonthlyExpense = plannedMonthlyExpense
        self.plannedNetSavings = plannedNetSavings
        self.manualAnnualDividend = manualAnnualDividend
        self.finnhubKey = finnhubKey
        self.kisAppKey = kisAppKey
        self.kisAppSecret = kisAppSecret
        self.dataGoKey = dataGoKey
    }

    // The number you must hit to be financially independent.
    var fireNumber: Double {
        guard safeWithdrawalRate > 0 else { return 0 }
        return targetAnnualExpense / safeWithdrawalRate
    }
}
