//
//  AppSupport.swift
//  FireTracker
//
//  여러 화면이 함께 쓰는 작은 장치들.
//    · 저장 실패 알림 — `try? context.save()` 로 삼키면 사용자는 저장된 줄 안다.
//    · 퇴사각 계산(FireOutlook) — 대시보드·위젯·알림이 같은 숫자를 말하게.
//    · 매달 알림(MonthlyReminder)
//

import SwiftUI
import SwiftData
import UserNotifications
#if !os(macOS)
import BackgroundTasks
#endif
import WidgetKit

// MARK: - 저장 실패 알림

/// 앱 어디서든 사용자에게 띄울 오류 한 건. RootView 가 알림창으로 보여 준다.
@MainActor
@Observable
final class AppAlerts {
    static let shared = AppAlerts()
    var message: String?

    func show(_ message: String) { self.message = message }
}

extension ModelContext {
    /// 저장하고, 실패하면 사용자에게 알린다. 성공 여부를 돌려준다 —
    /// "저장했어요" 같은 확인 표시는 true 일 때만 띄울 것.
    @MainActor
    @discardableResult
    func saveReporting(_ what: String = String(localized: "변경 내용")) -> Bool {
        do {
            try save()
            return true
        } catch {
            AppAlerts.shared.show(String(localized: "\(what) 저장에 실패했어요. 기기 저장 공간을 확인한 뒤 다시 시도해 주세요."))
            return false
        }
    }
}

// MARK: - 탭 이동

/// 시트·카드 안에서 다른 탭으로 보내야 할 때(예: 첫 화면 → 자산 탭).
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()
    var selectedTab = 0
    // 매도 알림을 눌러 들어오면 그 종목을 맨 위에 둔 '지금 할 일' 화면을 바로 띄운다.
    var sellFocus: UUID?
    var showSellSignals = false
    // Siri · Spotlight 에서 고른 자산 — 자산 탭이 그 자산을 열고 비운다 (→ FireIntents.swift)
    var openAsset: UUID?
    // 잔액 입력 화면(⌘N) · 새 자산(⇧⌘N) — 메뉴 막대 · 키보드 단축키가 연다.
    var showBalanceEntry = false
    // 설정 — 탭이 아니라 대시보드의 톱니 단추(맥은 ⌘,)가 여는 시트.
    var showSettings = false
    var addAssetRequested = false
    // 다른 앱(쿨타임)이 넘긴 "매달 아낀 돈" — 대시보드 '퇴사일을 앞당기려면' 첫 줄이 이 금액으로 계산한다.
    // 저장하지 않는다. 앱을 다시 켜면 기본 금액으로 돌아간다.
    var handoffSavings: Double?

    /// `firetracker://handoff/savings?monthly=<금액>` — 금액이 말이 될 때만 받아 대시보드를 연다.
    func open(_ url: URL) {
        guard url.scheme == "firetracker", url.host == "handoff", url.path == "/savings",
              let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                  .queryItems?.first(where: { $0.name == "monthly" })?.value,
              raw.count <= 9, let monthly = Int(raw), (1...100_000_000).contains(monthly)
        else { return }
        handoffSavings = Double(monthly)
        selectedTab = Tab.dashboard
    }

    enum Tab { static let dashboard = 0, assets = 1, journey = 2, calc = 3 }
}

// MARK: - 목표를 직접 정했는가

extension FireSettings {
    /// 기본값(월 300만 원·4%)을 그대로 두고 아무것도 넣지 않았다면 false.
    /// 이때 대시보드는 9억 목표를 '내 목표'처럼 보여 주지 않고 정하라고 권한다.
    var goalConfigured: Bool {
        UserDefaults.standard.bool(forKey: "goalConfigured")
            || targetAnnualExpense != untouchedAnnualExpense
            || safeWithdrawalRate != 0.04
            || currentAge > 0
            || plannedMonthlySavings != 0
    }

    static func markGoalConfigured() {
        UserDefaults.standard.set(true, forKey: "goalConfigured")
    }
}

// MARK: - 표기 통화

extension FireSettings {
    var currency: Currency { Currency.named(currencyCode) }

    /// 아무도 손대지 않은 기본 생활비 — 지금 통화의 크기로.
    var untouchedAnnualExpense: Double { currency.sized(Self.defaultAnnualExpense) }

    /// 표기 통화를 고른다. 적어 둔 금액은 환산하지 않는다 — 단위만 바뀐다.
    /// 아직 손대지 않은 기본 생활비만 새 통화의 크기로 맞춘다(3,600만원 → 36,000달러).
    func use(_ c: Currency) {
        if targetAnnualExpense == untouchedAnnualExpense {
            targetAnnualExpense = c.sized(Self.defaultAnnualExpense)
        }
        currencyCode = c.code
        Currency.current = c
    }
}

// MARK: - 퇴사각 (예상 FIRE 달성 시점)

/// 대시보드 맨 위 카드, 위젯, 매달 알림이 모두 이 계산 하나를 쓴다.
/// 기준: 순자산이 FIRE 목표 금액(연 지출 ÷ 인출률)에 닿는 때.
/// 매달 '계획한 월 저축'을 더하고 '예상 연 수익률'로 굴린다.
struct FireOutlook {
    let netWorth: Double
    let fireNumber: Double
    let monthlySavings: Double
    let annualReturn: Double
    let currentAge: Int

    init(netWorth: Double, settings: FireSettings) {
        self.netWorth = netWorth
        self.fireNumber = settings.fireNumber
        self.monthlySavings = settings.plannedMonthlySavings
        self.annualReturn = settings.expectedAnnualReturn
        self.currentAge = settings.currentAge
    }

    var progress: Double { fireNumber > 0 ? max(0, netWorth) / fireNumber : 0 }

    var years: Double? {
        guard fireNumber > 0 else { return nil }
        return FireEngine.yearsToFire(currentNetWorth: netWorth,
                                      fireNumber: fireNumber,
                                      monthlySavings: monthlySavings,
                                      annualReturn: annualReturn)
    }

    var date: Date? {
        guard let years else { return nil }
        return Calendar.gregorian.date(byAdding: .month, value: Int((years * 12).rounded()), to: Date())
    }

    var ageAtFire: Int? {
        guard currentAge > 0, let years else { return nil }
        return currentAge + Int(years)
    }

    func summary(goalConfigured: Bool, locked: Bool, widgetLocked: Bool = false) -> FireSummary {
        FireSummary(fireDate: date, ageAtFire: ageAtFire, progress: progress,
                    goalConfigured: goalConfigured, locked: locked, updatedAt: Date(),
                    widgetLocked: widgetLocked)
    }
}

extension FireSummary {
    /// 앱이 계산한 요약을 위젯에 넘긴다. 바뀌었을 때만 위젯을 다시 그린다.
    static func publish(_ summary: FireSummary) {
        if summary.save() {
            // visionOS 2 에는 위젯이 없다(위젯 확장은 iOS 에만 묶여 있다).
            #if !os(visionOS)
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        }
    }
}

// MARK: - 매달 알림

/// 매달 1일 아침, 지금 속도면 언제 그만둘 수 있는지 알려 준다.
/// 다시 열게 만드는 장치 — 자산 앱은 꾸준히 볼 때만 쓸모가 생긴다.
/// 문구는 앱을 열 때마다 최신 숫자로 다시 적어 둔다.
enum MonthlyReminder {
    static let enabledKey = "monthlyReminderEnabled"
    private static let id = "monthly-fire-reminder"

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    /// 권한을 묻고 켠다. 거절하면 false.
    static func enable(summary: FireSummary) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        UserDefaults.standard.set(granted, forKey: enabledKey)
        if granted { schedule(summary: summary) }
        return granted
    }

    static func disable() {
        UserDefaults.standard.set(false, forKey: enabledKey)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }

    /// 켜져 있을 때만 다음 알림 문구를 새 숫자로 바꿔 건다.
    static func reschedule(summary: FireSummary) {
        guard isEnabled else { return }
        schedule(summary: summary)
    }

    private static func schedule(summary: FireSummary) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "이번 달 퇴사각")
        content.body = body(for: summary)
        content.sound = .default

        var when = DateComponents()
        when.day = 1
        when.hour = 9
        let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }

    private static func body(for s: FireSummary) -> String {
        if s.locked {
            return String(localized: "새 달이 시작됐어요. 이번 달 자산을 확인해 보세요.")
        }
        guard s.goalConfigured, let when = s.fireDateText else {
            return String(localized: "새 달이 시작됐어요. 목표를 정하면 언제 그만둘 수 있는지 알려 드릴게요.")
        }
        let pct = Int((min(s.progress, 1) * 100).rounded())
        return String(localized: "지난번 계산으로는 \(when)에 그만둘 수 있어요(목표의 \(pct)%). 이번 달 자산을 확인해 보세요.")
    }
}

// MARK: - 매도 알림 (투자 원칙)

/// 사 둔 종목이 정해 둔 원칙에 닿으면 "지금 파세요" 라고 알린다. 오를 땐 알리지 않고 고점만 기억한다.
///  · 고점 대비 하락 — 갖고 있는 동안 본 가장 높은 값에서 N%(기본 10%) 빠지면
///  · 목표 매도가 — 살 때 정해 둔 값에 닿으면
/// 시세는 서버 없이 기기에서 받으므로, 앱이 쉬는 동안엔 iOS 가 백그라운드 갱신을
/// 허락할 때(보통 몇 시간 간격)만 확인된다 — 실시간 감시가 아니다.
enum SellWatch {
    static let taskID = "com.devkoan.FireTracker.sellWatch"
    static let stopChoices: [Double] = [0, 5, 10, 15, 20, 25, 30]
    private static let lastCheckKey = "sellWatch.lastCheck"
    private static let throttle: TimeInterval = 15 * 60

    static func supports(_ cls: AssetClass) -> Bool {
        cls == .stocks || cls == .fund || cls == .crypto
    }

    /// 시세를 받을 수 있고, 갖고 있고, 원칙이 하나라도 켜진 종목.
    static func isWatched(_ a: Asset) -> Bool {
        supports(a.assetClass) && a.autoPriced && a.quantity > 0
            && !a.symbol.trimmingCharacters(in: .whitespaces).isEmpty
            && (a.trailingStopPct > 0 || a.sellTargetPrice > 0)
    }

    /// 고점 대비 하락 알림이 울리는 값.
    static func stopPrice(_ a: Asset) -> Double? {
        guard a.trailingStopPct > 0, a.peakUnitPrice > 0 else { return nil }
        return a.peakUnitPrice * (1 - a.trailingStopPct / 100)
    }

    /// 화면에 보일 지금 상태. 알림과 같은 기준으로 '팔 때 · 준비 · 지켜보는 중'을 가른다.
    enum Signal: Int, Comparable {
        case stopHit = 0, targetHit, nearStop, nearTarget, holding
        static func < (l: Signal, r: Signal) -> Bool { l.rawValue < r.rawValue }
        var label: String {
            switch self {
            case .stopHit:    return String(localized: "지금 팔 때")
            case .targetHit:  return String(localized: "목표가 도달")
            case .nearStop:   return String(localized: "팔 준비")
            case .nearTarget: return String(localized: "목표가 근처")
            case .holding:    return String(localized: "지켜보는 중")
            }
        }
        var urgent: Bool { self == .stopHit || self == .targetHit }
    }

    /// 하락선에서 파는 게 무엇인가 — 평단보다 위면 번 돈을 지키는 익절, 아래면 손실을 끊는 손절.
    /// 하락선 하나가 두 몫을 한다: 산 뒤 오르지 못했으면 고점이 평단이라 '평단 −N%' 손절선이고,
    /// 오를수록 고점을 따라 올라가 평단을 넘으면 익절선이 된다.
    enum Exit { case takeProfit, stopLoss }

    struct Status {
        let signal: Signal
        let price: Double
        let peak: Double
        let floor: Double?
        let target: Double?
        /// 평단(1주당 산 값). 0 = 모름.
        let avg: Double
        /// 하락선에서 판다면 익절인지 손절인지. 이미 닿았으면 지금 값으로, 아니면 하락선 값으로 가른다. 평단을 모르면 nil.
        var exit: Exit? {
            guard let floor, avg > 0 else { return nil }
            let sellAt = signal == .stopHit ? price : floor
            return sellAt >= avg ? .takeProfit : .stopLoss
        }
        /// 칩에 쓸 말 — 하락선 신호는 익절·손절로 나눠 말한다.
        var label: String {
            switch (signal, exit) {
            case (.stopHit, .takeProfit?):  return String(localized: "익절할 때")
            case (.stopHit, .stopLoss?):    return String(localized: "손절할 때")
            case (.nearStop, .takeProfit?): return String(localized: "익절 준비")
            case (.nearStop, .stopLoss?):   return String(localized: "손절 준비")
            default:                        return signal.label
            }
        }
        /// 고점 대비 지금 몇 % 빠졌나(0.06 = −6%).
        var drawdown: Double { peak > 0 ? max(0, 1 - price / peak) : 0 }
        /// 하락 기준선까지 남은 폭(0.03 = 3% 더 빠지면 기준선).
        var roomToFloor: Double? { floor.map { price > 0 ? max(0, 1 - $0 / price) : 0 } }
        /// 목표가까지 남은 상승 폭.
        var toTarget: Double? { target.map { price > 0 ? $0 / price - 1 : 0 } }
    }

    /// 기준선 3% 안으로 들어오면 '준비', 목표가 5% 안이면 '근처'.
    static let nearStopBand = 0.03
    static let nearTargetBand = 0.05

    static func status(_ a: Asset) -> Status? {
        guard isWatched(a), a.unitPriceKRW > 0 else { return nil }
        let price = a.unitPriceKRW
        // 아직 한 번도 확인 전이면 evaluate 와 같은 규칙으로 고점을 어림한다.
        let avg = a.quantity > 0 ? a.averagePrice : 0
        let peak = a.peakUnitPrice > 0 ? max(a.peakUnitPrice, price) : max(price, avg)
        let floor = a.trailingStopPct > 0 ? peak * (1 - a.trailingStopPct / 100) : nil
        let target = a.sellTargetPrice > 0 ? a.sellTargetPrice : nil
        let signal: Signal
        if let floor, price <= floor { signal = .stopHit }
        else if let target, price >= target { signal = .targetHit }
        else if let floor, price <= floor * (1 + nearStopBand) { signal = .nearStop }
        else if let target, price >= target * (1 - nearTargetBand) { signal = .nearTarget }
        else { signal = .holding }
        return Status(signal: signal, price: price, peak: peak, floor: floor, target: target, avg: avg)
    }

    /// 주식·펀드·코인을 갖고 있지만 시세를 못 받아 원칙을 지켜보지 못하는 종목.
    static func isUnwatchable(_ a: Asset) -> Bool {
        supports(a.assetClass) && a.amount > 0 && !isWatched(a)
            && (a.trailingStopPct > 0 || a.sellTargetPrice > 0)
    }

    // MARK: 다시 사는 원칙 — 파는 원칙을 거꾸로
    // 다 판 종목(또는 아직 안 산 관심 종목)은 그 뒤 가장 낮은 값을 기억한다.
    //  · 1차: 저점에서 reentryPct 만큼 오르면 3분의 1
    //  · 2차·3차: 1차 값보다 reentryStepPct, 그 두 배만큼 오르면 3분의 1씩
    // 산 몫은 다시 산 날부터 고점을 새로 잡아 파는 원칙이 지킨다.
    // 신호를 받고도 사지 않은 채 저점을 다시 깨면 처음부터 다시 지켜본다.

    static let reentryChoices: [Double] = [0, 5, 10, 15, 20, 25, 30]
    static let reentryStepChoices: [Double] = [3, 5, 7, 10, 15]
    static let tranches = 3

    private static func hasSymbolPrice(_ a: Asset) -> Bool {
        supports(a.assetClass) && a.autoPriced
            && !a.symbol.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// 마지막 신호 몫을 아직 안 샀나 — 신호 때보다 수량이 늘지 않았으면.
    static func hasPendingBuy(_ a: Asset) -> Bool {
        a.reentryStage >= 1 && a.quantity <= a.reentryQtyAtSignal + 1e-9
    }

    /// 다시 살 때를 지켜보는 종목 — 갖고 있지 않거나, 나눠 사는 중이거나, 산다고 알린 몫을 아직 안 산 종목.
    static func isReentryWatched(_ a: Asset) -> Bool {
        hasSymbolPrice(a) && a.reentryPct > 0
            && (a.quantity <= 0 || (1..<tranches).contains(a.reentryStage) || hasPendingBuy(a))
    }

    /// 다음 몫(stage+1)을 살 값. 1차는 저점 기준, 2·3차는 1차 신호 값 기준.
    static func reentryTrigger(stage: Int, trough: Double, base: Double, pct: Double, step: Double) -> Double? {
        guard stage < tranches else { return nil }
        if stage == 0 { return trough > 0 ? trough * (1 + pct / 100) : nil }
        return base > 0 ? base * (1 + Double(stage) * step / 100) : nil
    }

    private static func lastSellPrice(_ a: Asset) -> Double? {
        a.recentTrades.first { $0.kind == .sell && $0.unitPrice > 0 }?.unitPrice
    }

    struct ReentryStatus {
        let price: Double
        /// 판 뒤 저점(1차 전이면 지금 값까지 넣은 어림).
        let trough: Double
        /// 1차 신호 값. 0 = 아직.
        let base: Double
        /// 알린 단계 0~3.
        let stage: Int
        /// 지금 사야 할 몫(1~3). nil = 지금은 기다리는 때.
        let buyNow: Int?
        /// 다음 몫과 그 값.
        let nextTranche: Int?
        let nextPrice: Double?
        let pct: Double
        /// 저점에서 몇 % 올랐나(0.04 = +4%).
        var riseFromTrough: Double { trough > 0 ? max(0, price / trough - 1) : 0 }
        /// 다음 값까지 남은 상승 폭.
        var toNext: Double? { nextPrice.map { price > 0 ? max(0, $0 / price - 1) : 0 } }
    }

    static func reentryStatus(_ a: Asset) -> ReentryStatus? {
        guard isReentryWatched(a), a.unitPriceKRW > 0 else { return nil }
        let price = a.unitPriceKRW
        var stage = a.reentryStage
        var base = a.reentryBasePrice
        var trough = a.troughUnitPrice
        // evaluate 와 같은 규칙으로 — 사지 않은 채 저점을 깼으면 처음부터.
        if a.quantity <= 0, stage > 0, trough > 0, price < trough { stage = 0; base = 0 }
        if stage == 0 {
            let start = trough > 0 ? trough : (lastSellPrice(a) ?? price)
            trough = min(start, price)
        }
        let step = a.reentryStepPct
        var buyNow: Int? = stage >= 1 && a.quantity <= a.reentryQtyAtSignal + 1e-9 ? stage : nil
        // 아직 확인 전이라도 지금 값이 다음 선을 넘었으면 그 몫이 지금 살 몫.
        if let t = reentryTrigger(stage: stage, trough: trough, base: base, pct: a.reentryPct, step: step),
           price >= t {
            if stage == 0 { base = price }
            stage += 1
            buyNow = stage
        }
        let next = stage < tranches ? stage + 1 : nil
        let nextPrice = reentryTrigger(stage: stage, trough: trough, base: base, pct: a.reentryPct, step: step)
        return ReentryStatus(price: price, trough: trough, base: base, stage: stage, buyNow: buyNow,
                             nextTranche: next, nextPrice: nextPrice, pct: a.reentryPct)
    }

    /// 다 팔았을 때 부른다 — 다시 사는 원칙을 처음부터.
    static func resetReentry(_ a: Asset) {
        a.troughUnitPrice = 0
        a.reentryStage = 0
        a.reentryBasePrice = 0
        a.reentryQtyAtSignal = 0
    }

    /// 표기 통화가 바뀌었다 — 기억해 둔 시세 · 고점 · 저점은 옛 통화의 값이라 지운다.
    /// 다음 시세부터 새 통화로 다시 잡는다. 직접 정한 목표가는 사용자의 숫자라 그대로 둔다.
    static func forgetPrices(_ assets: [Asset]) {
        for a in assets {
            a.unitPriceKRW = 0
            a.peakUnitPrice = 0
            a.stopAlertedPeak = 0
            resetReentry(a)
        }
    }

    /// 새 시세를 넣은 뒤 부른다. 저점을 갱신하고, 다음 몫을 살 값에 닿았으면 알린다.
    static func evaluateReentry(_ a: Asset) {
        guard isReentryWatched(a), a.unitPriceKRW > 0 else { return }
        let price = a.unitPriceKRW
        if a.quantity <= 0, a.reentryStage > 0, a.troughUnitPrice > 0, price < a.troughUnitPrice {
            a.reentryStage = 0
            a.reentryBasePrice = 0
            a.reentryQtyAtSignal = 0
        }
        if a.reentryStage == 0 {
            let start = a.troughUnitPrice > 0 ? a.troughUnitPrice : (lastSellPrice(a) ?? price)
            a.troughUnitPrice = min(start, price)
        }
        guard let trigger = reentryTrigger(stage: a.reentryStage, trough: a.troughUnitPrice,
                                           base: a.reentryBasePrice, pct: a.reentryPct,
                                           step: a.reentryStepPct),
              price >= trigger else { return }
        if a.reentryStage == 0 { a.reentryBasePrice = price }
        a.reentryStage += 1
        a.reentryQtyAtSignal = a.quantity
        let n = String(a.reentryStage)
        let body: String
        if a.reentryStage == 1 {
            let rise = Fmt.number((((price / a.troughUnitPrice) - 1) * 1000).rounded() / 10)
            body = String(localized: "판 뒤 저점 \(Fmt.money(a.troughUnitPrice))에서 \(rise)% 올랐어요(지금 \(Fmt.money(price))). 정해 둔 대로 3분의 1을 사 주세요.")
        } else {
            let rise = Fmt.number((((price / a.reentryBasePrice) - 1) * 1000).rounded() / 10)
            body = String(localized: "1차 신호 \(Fmt.money(a.reentryBasePrice))보다 \(rise)% 더 올랐어요(지금 \(Fmt.money(price))). 정해 둔 대로 3분의 1을 더 사 주세요.")
        }
        notify(a, id: "buy\(n)", title: String(localized: "\(a.name): 다시 살 때예요(\(n)/3)"), body: body,
               lockedBody: String(localized: "정해 둔 매수 원칙에 닿았어요. 앱에서 확인해 주세요."))
    }

    /// 새 시세(unitPriceKRW)를 넣은 뒤 부른다. 고점을 갱신하고, 원칙에 닿았으면 알린다.
    static func evaluate(_ a: Asset) {
        evaluateReentry(a)
        guard isWatched(a), a.unitPriceKRW > 0 else { return }
        let price = a.unitPriceKRW
        // 처음 볼 땐 평단과 지금 값 중 큰 쪽을 고점으로 — 산 값에서 빠져도 알린다.
        if a.peakUnitPrice <= 0 {
            let avg = a.costBasis > 0 ? a.costBasis / a.quantity : 0
            a.peakUnitPrice = max(price, avg)
        }
        // 오를 땐 조용히 고점만 올린다. 새 고점이면 하락 알림도 다시 켜진다.
        if price > a.peakUnitPrice { a.peakUnitPrice = price }

        if let floor = stopPrice(a), price <= floor, a.stopAlertedPeak != a.peakUnitPrice {
            a.stopAlertedPeak = a.peakUnitPrice
            let avg = a.averagePrice
            let title = avg <= 0 ? String(localized: "\(a.name): 지금 팔 때예요")
                : price >= avg ? String(localized: "\(a.name): 익절할 때예요")
                : String(localized: "\(a.name): 손절할 때예요")
            notify(a, id: "stop", title: title,
                   body: String(localized: "고점 \(Fmt.money(a.peakUnitPrice))에서 \(Fmt.trimNumber(a.trailingStopPct))% 넘게 빠졌어요(지금 \(Fmt.money(price))). 정해 둔 원칙대로 팔아 주세요."))
        }
        if a.sellTargetPrice > 0, price >= a.sellTargetPrice, a.targetAlertedFor != a.sellTargetPrice {
            a.targetAlertedFor = a.sellTargetPrice
            notify(a, id: "target", title: String(localized: "\(a.name): 목표가에 닿았어요"),
                   body: String(localized: "살 때 정한 \(Fmt.money(a.sellTargetPrice))에 닿았어요(지금 \(Fmt.money(price))). 팔기로 한 가격이에요."))
        }
    }

    private static func notify(_ a: Asset, id: String, title: String, body: String, lockedBody: String? = nil) {
        // 데모 종목으로는 알리지 않는다.
        guard !DemoData.isActive else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        // 앱 잠금을 켰으면 잠금 화면에 금액을 내보이지 않는다.
        content.body = UserDefaults.standard.bool(forKey: "appLockEnabled")
            ? (lockedBody ?? String(localized: "정해 둔 매도 원칙에 닿았어요. 앱에서 확인해 주세요.")) : body
        content.sound = .default
        content.userInfo = ["sellAssetKey": a.key.uuidString]
        let request = UNNotificationRequest(identifier: "sell-\(id)-\(a.key.uuidString)",
                                            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// 알림 권한을 묻는다(이미 정했으면 조용히 지나감). 원칙을 처음 정할 때 부른다.
    static func requestPermission() async {
        _ = try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// 지켜보는 종목만 시세를 새로 받아 원칙을 확인한다. 앱 복귀·백그라운드 갱신에서 부른다.
    @MainActor
    static func checkPrices(container: ModelContainer, force: Bool = false) async {
        let context = container.mainContext
        let defaults = UserDefaults.standard
        let last = defaults.double(forKey: lastCheckKey)
        if !force, last > 0, Date().timeIntervalSince1970 - last < throttle { return }
        guard !DemoData.isActive else { return }

        let assets = ((try? context.fetch(FetchDescriptor<Asset>())) ?? [])
            .filter { isWatched($0) || isReentryWatched($0) }
        guard !assets.isEmpty else { return }
        let settings = (try? context.fetch(FetchDescriptor<FireSettings>()))?.first ?? FireSettings()
        defaults.set(Date().timeIntervalSince1970, forKey: lastCheckKey)

        for a in assets {
            guard let r = try? await PriceService.autoValue(
                assetClass: a.assetClass, symbol: a.symbol, name: a.name,
                quantity: a.quantity, currency: a.currency, date: Date(),
                finnhubKey: settings.finnhubKey, kisAppKey: settings.kisAppKey,
                kisAppSecret: settings.kisAppSecret, dataGoKey: settings.dataGoKey
            ), r.unit > 0 else { continue }
            a.amount = r.amount.rounded()
            a.unitPriceKRW = r.unit
            a.lastPriced = Date()
            evaluate(a)
        }
        try? context.save()
    }

    /// 다음 백그라운드 확인을 iOS 에 부탁한다. 언제 깨울지는 iOS 가 정한다(빨라야 1시간 뒤).
    static func scheduleBackgroundCheck() {
        #if !os(macOS)
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
        #endif
    }
}

/// 앱을 보고 있을 때도 매도 알림을 배너로 띄운다(기본은 앱이 켜져 있으면 숨김).
final class ForegroundNotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ForegroundNotificationPresenter()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// 매도 알림을 누르면 그냥 앱만 열지 않고, 그 종목과 할 일을 바로 보여 준다.
    /// `@MainActor` 가 없으면 끝났다는 답이 메인 밖에서 나가 UIKit 이 앱을 멈춘다(알림을 누르면 꺼짐).
    @MainActor
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        guard let raw = response.notification.request.content.userInfo["sellAssetKey"] as? String,
              let key = UUID(uuidString: raw) else { return }
        await MainActor.run {
            AppRouter.shared.sellFocus = key
            AppRouter.shared.showSellSignals = true
        }
    }
}
