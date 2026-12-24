import SwiftUI
import SwiftData
import LocalAuthentication
import CoreData
import WidgetKit
import LeeoKit

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsList: [FireSettings]
    @Query(sort: \Asset.sortOrder) private var assets: [Asset]
    @Query(sort: \NetWorthSnapshot.date) private var snapshots: [NetWorthSnapshot]
    @StateObject private var refresher = RefreshManager()
    // 오늘 기록 갱신을 잠깐 미룬다 — 가져오기처럼 여러 자산이 잇달아 바뀌면 마지막에 한 번만.
    @State private var recordTask: Task<Void, Never>?
    @EnvironmentObject private var pro: LeeoStore
    @AppStorage("amountNumbersOnly") private var amountNumbersOnly = false
    @AppStorage(DemoData.activeKey) private var demoActive = false
    @AppStorage("appLockEnabled") private var lockEnabled = false
    @AppStorage(Onboarding.seenKey) private var hasSeenOnboarding = false
    /// 새로 깐 첫 실행 — 질문 몇 개로 내 퇴사일을 내 보는 안내(QuickStartView(firstRun:)).
    @State private var showOnboarding = false
    // 시트·카드에서도 탭을 옮길 수 있게 공용 라우터에 둔다.
    @Bindable private var router = AppRouter.shared
    @Bindable private var alerts = AppAlerts.shared
    @Environment(\.foldLayout) private var fold

    // 온보딩 대신 — 아무 데이터도 없는 첫 사용자거나, 데모를 보는 중일 때만
    // 최상단에 데모 토글 배너를 띄운다.
    private var showDemoBanner: Bool {
        // 동기화 중에 데모를 켜면 다른 기기의 실데이터까지 지워지므로 아예 띄우지 않는다.
        guard !SyncManager.activeThisLaunch || demoActive else { return false }
        #if DEBUG
        if ShotMode.isOn { return false }
        #endif
        return demoActive || (assets.isEmpty && snapshots.isEmpty)
    }

    // 자산 상태 지문 — 어느 탭에서든 자산이 추가·수정·삭제되거나 시세가 갱신되면
    // 값이 바뀐다. 바뀔 때마다 오늘 기록을 자동 갱신해, 저장 버튼 없이도
    // 변동이 생긴 날의 기록과 변화량이 앱에 그대로 남는다.
    private var assetsFingerprint: Int {
        var h = Hasher()
        for a in assets {
            h.combine(a.key)
            h.combine(a.amount)
            h.combine(a.quantity)
            h.combine(a.costBasis)
            h.combine(a.assetClassRaw)
        }
        return h.finalize()
    }

    /// 설정의 표기 통화. 설정이 아직 없으면(첫 프레임) 지난번 통화 그대로.
    private var currency: Currency { settingsList.first?.currency ?? Currency.current }

    var body: some View {
        // 금액 표기 모드를 전역 포매터에 반영. 이 값을 읽으므로 토글이 바뀌면
        // RootView가 다시 그려지고, 그 안에서 만들어진 모든 탭도 새 표기로 갱신된다.
        let _ = (Fmt.numbersOnly = amountNumbersOnly)
        // 표기 통화도 같다 — 설정(iCloud 로 내려온 것 포함)이 원본이고 포매터는 그것을 따른다.
        let _ = (Currency.current = currency)
        AppLockGate {
            VStack(spacing: 0) {
            if showDemoBanner {
                demoBanner
                    // 가로로 펴면 접힌 선을 넘지 않게 왼쪽 판 폭까지만.
                    .frame(maxWidth: fold.posture == .innerLandscape ? fold.leadEnd : .infinity,
                           alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            TabView(selection: $router.selectedTab) {
            DashboardView()
                // 아이패드 · 맥 · 비전에서 카드가 창 끝까지 늘어나지 않게 읽기 좋은 폭으로.
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .background(Theme.bg.ignoresSafeArea())
                .tabItem { Label("대시보드", systemImage: "flame.fill") }
                .tag(0)

            // 아이폰 듀오를 펴면 왼쪽(세로면 아래)에 이 탭, 오른쪽(위)에 대시보드가 선다.
            // 접혀 있거나 보통 아이폰이면 `FoldTab` 은 이 탭만 그린다. 지금 화면 그대로.
            FoldTab { AssetsView() }
                .tabItem { Label("자산", systemImage: currency.coinIcon + ".fill") }
                .tag(1)

            FoldTab { TrendView() }
                .tabItem { Label("여정", systemImage: "chart.xyaxis.line") }
                .tag(2)

            FoldTab { SimulatorView() }
                .tabItem { Label("계산", systemImage: "plus.forwardslash.minus") }
                .tag(3)

        }
        // 통화가 바뀌면 모든 탭을 새로 그린다 — 금액 글은 뷰의 입력이 아니라 전역 포매터에서 나오므로.
        .id(currency.code)
        .tint(Theme.accentText)
        // 펴면 시스템 탭바 대신 고르는 쪽 판 바닥에 막대가 선다. 대시보드는 늘 오른쪽 판에 있다.
        // 맥은 접히지 않으니 창 위 탭 그대로.
        #if !os(macOS)
        .foldTabBar(items: FoldTab<EmptyView>.items,
                    selected: router.selectedTab == 0 ? 1 : router.selectedTab) { router.selectedTab = $0 }
        #endif
        .foldDashboardRedirect(selectedTab: $router.selectedTab)
        // Bigger baseline text, but still scales with the system text-size
        // setting (floor at xLarge, capped before the extreme accessibility
        // sizes that would break the dense card layouts).
        .dynamicTypeSize(.xLarge ... .accessibility1)
        // Dismiss the keyboard when switching tabs (e.g. leaving 설정 mid-edit).
        .onChange(of: router.selectedTab) { _, _ in
            dismissKeyboard()
        }
        .onAppear {
            bootstrapSettings()
            #if DEBUG
            ShotMode.apply(context: context, demoActive: demoActive)
            #endif
            decideOnboarding()
            // 익명 사용 스냅샷 — 지표를 먼저 채운 다음 보낸다(첫 실행에도 값이 실리도록).
            reportUsage()
            publishSummary()
            if SyncManager.activeThisLaunch { SyncManager.dedupe(context: context) }
        }
        // 자산에 변동이 생기면(어느 탭이든) 오늘 기록을 자동 갱신 — 수동 저장 불필요.
        .onChange(of: assetsFingerprint) { _, _ in
            recordTask?.cancel()
            recordTask = Task {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                let s = settingsList.first ?? FireSettings()
                refresher.upsertCurrentPeriodSnapshot(
                    assets: assets, settings: s, snapshots: snapshots, context: context
                )
                updateUsageMetrics()
                publishSummary()
            }
        }
        // 통화를 바꿨다 — 기억해 둔 시세는 옛 통화의 값이라 지우고, 자동 시세 종목을 새 통화로 다시 받는다.
        .onChange(of: currency.code) { _, _ in
            SellWatch.forgetPrices(assets)
            Task {
                await refresher.refresh(assets: assets, settings: settingsList.first ?? FireSettings(), context: context)
            }
        }
        // 목표가 바뀌어도 위젯·알림 문구를 새 숫자로.
        .onChange(of: settingsFingerprint) { _, _ in publishSummary() }
        .onChange(of: lockEnabled) { _, _ in publishSummary() }
        // 칸이 바뀌면(구매 · 만료 · 복원) 위젯을 열거나 닫는다.
        .onChange(of: pro.access.allows(ProFeature.widget.rawValue)) { _, _ in publishSummary() }
        .alert("저장하지 못했어요",
               isPresented: Binding(get: { alerts.message != nil },
                                    set: { if !$0 { alerts.message = nil } })) {
            Button("확인", role: .cancel) { alerts.message = nil }
        } message: {
            Text(alerts.message ?? "")
        }
        // 매도 알림을 눌러 들어오면 그 종목의 할 일을 바로 띄운다.
        .sheet(isPresented: $router.showSellSignals, onDismiss: { router.sellFocus = nil }) {
            NavigationStack { SellSignalsView(focus: router.sellFocus, asSheet: true) }
        }
        // 첫 실행 안내. 맥에는 전체 화면 덮개가 없어 창 위 시트로.
        #if os(macOS)
        .sheet(isPresented: $showOnboarding) {
            QuickStartView(firstRun: true).frame(minWidth: 520, minHeight: 640)
        }
        #else
        .fullScreenCover(isPresented: $showOnboarding) { QuickStartView(firstRun: true) }
        #endif
        // 월말 잔액 입력 — ⌘N 이나 자산 탭의 + 메뉴에서.
        .sheet(isPresented: $router.showBalanceEntry) { BalanceEntryView() }
        // 설정은 날마다 보는 화면이 아니라 탭 대신 시트로 — 대시보드의 톱니 단추가 연다.
        .sheet(isPresented: $router.showSettings) {
            SettingsView()
                #if os(macOS)
                .frame(minWidth: 520, minHeight: 640)
                #endif
        }
        // 다른 기기의 변경이 내려오면 같은 날 기록·설정이 둘이 될 수 있다 — 하나만 남긴다.
        .onReceive(NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange)) { _ in
            guard SyncManager.activeThisLaunch else { return }
            SyncManager.dedupe(context: context)
        }
        #if DEBUG
        .modifier(ShotSheet())
        #endif
        .environmentObject(refresher)
        // 유료가 되면 콘페티, 이미 유료인 사람에게는 한 번 감사 인사.
        .leeoCelebrations(appName: FireTrackerSpec.displayName)
        // 앱 시작 시 — 마지막 갱신이 7일 이상 지났으면 시세·배당을 자동 갱신하고,
        // 이번 달 기록이 없으면 최신 평가액으로 월 1회 자동 스냅샷을 남긴다.
        .task {
            let s = settingsList.first ?? FireSettings()
            await refresher.refreshIfStale(
                assets: assets, settings: s, context: context, maxAge: RefreshManager.weekly
            )
            refresher.autoRecordIfNeeded(
                assets: assets, settings: s, snapshots: snapshots, context: context
            )
        }
        }
        }
    }

    /// 새로 깐 사람에게만 첫 실행 안내를 띄운다. 이미 쓰던 사람(자산 · 기록 · 목표 · 데모)은 본 것으로 둔다.
    private func decideOnboarding() {
        #if DEBUG
        // `-ForceOnboarding`: 쓰던 사람이어도 안내를 띄운다. 출시 빌드에는 없다.
        if ProcessInfo.processInfo.arguments.contains("-ForceOnboarding") {
            hasSeenOnboarding = false
            showOnboarding = true
            return
        }
        #endif
        guard !hasSeenOnboarding, !Onboarding.suppressed else { return }
        if !assets.isEmpty || !snapshots.isEmpty || demoActive || settingsList.first?.goalConfigured == true {
            hasSeenOnboarding = true
        } else {
            showOnboarding = true
        }
    }

    // 최상단 데모 토글 배너 — 온보딩 대신, 스위치 하나로 데모 데이터를 넣었다 뺐다.
    private var demoBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.subheadline)
                .foregroundStyle(Theme.accentText)
            VStack(alignment: .leading, spacing: 1) {
                Text(demoActive ? "데모 데이터로 보는 중" : "처음이신가요?")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(demoActive
                     ? "데모 중에 넣은 내용은 끄면 사라져요. 끄면 내 데이터로 돌아가요."
                     : "켜면 가상 인물의 자산으로 앱을 둘러볼 수 있어요.")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecond)
            }
            Spacer()
            Toggle("", isOn: demoToggleBinding)
                .labelsHidden()
                .tint(Theme.accentText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.surface)
        .overlay(alignment: .bottom) { Theme.hairline.frame(height: 0.5) }
    }

    // 켜면 지금 데이터를 스태시에 보관하고 데모로, 끄면 스태시에서 그대로 복귀 —
    // 데이터가 사라지지 않으니 확인 없이 바로 토글한다.
    private var demoToggleBinding: Binding<Bool> {
        Binding(
            get: { demoActive },
            set: { on in
                withAnimation {
                    if on {
                        try? DemoData.enable(context: context)
                        AppUsage.log(.demoOn)
                    }
                    else { try? DemoData.disable(context: context) }
                }
            }
        )
    }

    // 목표 입력이 바뀌면 값이 바뀐다 — 위젯·알림 갱신 신호.
    private var settingsFingerprint: Int {
        guard let s = settingsList.first else { return 0 }
        var h = Hasher()
        h.combine(s.targetAnnualExpense)
        h.combine(s.safeWithdrawalRate)
        h.combine(s.expectedAnnualReturn)
        h.combine(s.plannedMonthlySavings)
        h.combine(s.currentAge)
        return h.finalize()
    }

    // 퇴사각 요약을 위젯에 넘기고, 매달 알림 문구도 새 숫자로 다시 건다.
    // 데모를 보는 중엔 남의 숫자라 내보내지 않는다.
    private func publishSummary() {
        guard !demoActive, let s = settingsList.first else { return }
        let net = assets.isEmpty
            ? (snapshots.last?.netWorth ?? 0)
            : assets.reduce(0) { $0 + $1.netValue }
        let summary = FireOutlook(netWorth: net, settings: s)
            .summary(goalConfigured: s.goalConfigured, locked: lockEnabled,
                     widgetLocked: !pro.access.allows(ProFeature.widget.rawValue))
        FireSummary.publish(summary)
        MonthlyReminder.reschedule(summary: summary)
    }

    // 대시보드에 실어 보낼 이 앱만의 지표 — 개수와 on/off 뿐, 금액은 나가지 않는다.
    private func updateUsageMetrics() {
        let s = settingsList.first
        AppUsage.updateMetrics(
            assetCount: assets.count,
            debtCount: assets.filter(\.isDebt).count,
            autoPricedCount: assets.filter(\.autoPriced).count,
            tradeCount: assets.reduce(0) { $0 + $1.tradeList.count },
            snapshotCount: snapshots.count,
            hasGoal: (s?.monthsToRetire) != nil,
            hasPriceKey: !(s?.dataGoKey.isEmpty ?? true)
        )
    }

    private func reportUsage() {
        updateUsageMetrics()
        AppUsage.reportSnapshot()
    }

    // Ensure exactly one settings record exists.
    private func bootstrapSettings() {
        if settingsList.isEmpty {
            context.insert(FireSettings())
            try? context.save()
        }

        #if canImport(UIKit)
        // Bars use dynamic colors so they adapt to light/dark automatically.
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithOpaqueBackground()
        tabAppearance.backgroundColor = Theme.surfaceUI
        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance

        // Opaque nav bar when scrolled so content doesn't bleed through the
        // title. Leave the scroll-edge (top) appearance at its transparent
        // default so the large title still shows.
        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = Theme.bgUI
        navAppearance.shadowColor = .clear
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = navAppearance
        #endif
    }
}

// Hides the app content behind a biometric lock. When 설정 > 보안 > 앱 잠금 is on,
// content stays covered until Face ID / Touch ID (or the device passcode)
// succeeds, and is re-covered whenever the app leaves the foreground — so a
// glance at launch, or the app-switcher snapshot, never reveals balances.
struct AppLockGate<Content: View>: View {
    @ViewBuilder var content: () -> Content

    @AppStorage("appLockEnabled") private var lockEnabled = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var isUnlocked = false
    @State private var authenticating = false

    var body: some View {
        ZStack {
            content()
                .blur(radius: covered ? 30 : 0)
                .allowsHitTesting(!covered)

            if covered {
                // 펼친 화면에서는 고르는 쪽 판에만 선다(접힌 선 위에 자물쇠가 걸치지 않게).
                lockScreen.foldConfined()
            }
        }
        .onAppear(perform: syncLockState)
        .onChange(of: lockEnabled) { _, _ in syncLockState() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                if lockEnabled && !isUnlocked { authenticate() }
            case .background:
                // Re-arm the lock so returning to the app requires auth again.
                if lockEnabled { isUnlocked = false }
            default:
                break
            }
        }
    }

    // Cover the content while locked, or any time the app isn't active (app
    // switcher, incoming call) so balances never flash in a snapshot.
    private var covered: Bool {
        guard lockEnabled else { return false }
        return !isUnlocked || scenePhase != .active
    }

    private func syncLockState() {
        if lockEnabled {
            if !isUnlocked { authenticate() }
        } else {
            isUnlocked = true
        }
    }

    private func authenticate() {
        guard lockEnabled, !isUnlocked, !authenticating else { return }
        let context = LAContext()
        context.localizedFallbackTitle = String(localized: "기기 암호 입력")
        var error: NSError?
        // Biometrics with passcode fallback, so a failed Face ID can still
        // unlock via the device passcode.
        let policy: LAPolicy = .deviceOwnerAuthentication
        guard context.canEvaluatePolicy(policy, error: &error) else {
            // No biometrics or passcode set → never lock the owner out of their
            // own data; treat as unlocked.
            isUnlocked = true
            return
        }
        authenticating = true
        context.evaluatePolicy(policy,
                               localizedReason: String(localized: "자산 정보를 보려면 인증이 필요합니다.")) { success, _ in
            Task { @MainActor in
                authenticating = false
                if success { isUnlocked = true }
            }
        }
    }

    private var lockScreen: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(.largeTitle))
                    .foregroundStyle(Theme.accentText)
                VStack(spacing: 6) {
                    Text("자산 정보 보호 중")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("인증 후 자산이 표시됩니다.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecond)
                }
                // Only offer the unlock button while the app is actually active;
                // hidden in the app-switcher snapshot.
                if scenePhase == .active {
                    Button(action: authenticate) {
                        HStack(spacing: 8) {
                            Image(systemName: "faceid")
                            Text("잠금 해제")
                                .font(.subheadline.weight(.semibold))
                        }
                        .padding(.horizontal, 22)
                        .padding(.vertical, 13)
                        .background(Theme.accent)
                        .foregroundStyle(Color.black)
                        .clipShape(Capsule())
                    }
                    .padding(.top, 8)
                }
            }
            .padding(40)
        }
    }
}

// MARK: - 넓은 창 (아이패드 · 맥 · 비전)

extension View {
    /// 넓은 창이면 이 판을 펼친 듀오처럼 나눈다: 왼쪽 고른 탭 | 오른쪽 대시보드.
    /// 자산을 보고 고치는 동안 퇴사 날짜가 옆에서 바로 바뀐다. 듀오에서 다듬은 나누기를 그대로 쓴다.
    /// 탭 판 안쪽(`FoldSplitView`)에만 건다 — 탭바는 그 기기의 시스템 탭바(아이패드 위 · 비전 옆)를 그대로 둔다.
    func wideSplit() -> some View { modifier(WideSplit()) }
}

private struct WideSplit: ViewModifier {
    @Environment(\.foldLayout) private var fold
    @State private var frame: CGRect = .zero

    /// 이보다 넓으면 나눈다. 판 하나가 큰 아이폰 폭(약 440pt) 이상이 되는 폭.
    static let minWidth: CGFloat = 900

    private var layout: FoldLayout {
        guard !fold.isUnfolded, !Self.isPhone, frame.width >= Self.minWidth else { return fold }
        return FoldLayout(posture: .innerLandscape, windowSize: frame.size, windowOrigin: frame.origin)
    }

    private static var isPhone: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone
        #else
        false
        #endif
    }

    func body(content: Content) -> some View {
        content
            .environment(\.foldLayout, layout)
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { frame = proxy.frame(in: .global) }
                        .onChange(of: proxy.frame(in: .global)) { _, now in frame = now }
                }
                .ignoresSafeArea()
            }
    }
}

// MARK: - 아이폰 듀오

/// 펼친 화면의 탭 한 장: 왼쪽(세로면 아래) 고른 탭 | 오른쪽(위) 대시보드.
/// 대시보드는 "언제 그만둘 수 있나"의 답이라, 자산을 고치고 계산을 돌리는 동안 옆에서 바로 바뀐다.
/// 고르는 쪽은 `FoldSplitView` 가 같은 뷰로 두므로 펴고 접어도 보던 화면이 이어진다.
struct FoldTab<Choose: View>: View {
    @ViewBuilder let choose: () -> Choose

    var body: some View {
        FoldSplitView {
            choose()
        } result: {
            DashboardView()
                // 오른쪽 판 안에서는 접히지 않은 화면처럼 선다.
                .environment(\.foldLayout, .single)
        }
        // 아이패드 · 맥 · 비전의 넓은 창도 같은 두 판으로. 두 판 사이도 같은 바탕.
        .wideSplit()
        .background(Theme.bg.ignoresSafeArea())
        #if !os(macOS)
        .foldTabBarRoom()
        #endif
    }
}

#if !os(macOS)
extension FoldTab where Choose == EmptyView {
    /// 펼쳤을 때 고르는 쪽 판 바닥에 서는 칸. 대시보드(0)는 늘 오른쪽 판에 있으므로 빠진다.
    @MainActor static var items: [FoldTabBar<Int>.Item] {
        [
            .init(value: AppRouter.Tab.assets, title: String(localized: "자산"), symbol: Currency.current.coinIcon + ".fill"),
            .init(value: AppRouter.Tab.journey, title: String(localized: "여정"), symbol: "chart.xyaxis.line"),
            .init(value: AppRouter.Tab.calc, title: String(localized: "계산"), symbol: "plus.forwardslash.minus"),
        ]
    }
}
#endif

extension View {
    /// 펼친 화면에서 대시보드 탭에 있으면 자산 탭으로 옮긴다. 대시보드는 그 오른쪽 판에 그대로 서 있다.
    func foldDashboardRedirect(selectedTab: Binding<Int>) -> some View {
        modifier(FoldDashboardRedirect(selectedTab: selectedTab))
    }
}

private struct FoldDashboardRedirect: ViewModifier {
    @Environment(\.foldLayout) private var fold
    @Binding var selectedTab: Int

    func body(content: Content) -> some View {
        content
            .onChange(of: fold.isUnfolded, initial: true) { _, _ in redirect() }
            .onChange(of: selectedTab) { _, _ in redirect() }
    }

    private func redirect() {
        if fold.isUnfolded, selectedTab == AppRouter.Tab.dashboard { selectedTab = AppRouter.Tab.assets }
    }
}

/// 첫 실행 안내(→ QuickStartView(firstRun:)). 끝까지 가거나 건너뛰면 다시 뜨지 않는다.
enum Onboarding {
    static let seenKey = "hasSeenOnboarding"

    /// 스크린샷 · 시험 실행에서는 띄우지 않는다(데모는 이미 쓰던 사람으로 본다).
    static var suppressed: Bool {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return true }
        #if DEBUG
        if ShotMode.isOn { return true }
        #endif
        return false
    }
}

#if DEBUG
// 스토어 스크린샷용 — `-shotMode YES -shotTab 2` 로 띄우면 데모 데이터를 넣고 그 탭을 연다(배너는 숨김).
// `-shotSheet sell|future|mood|import|paywall|gift|takehome|lifeinfo` 를 더하면 그 화면을 시트로 바로 띄우고, `-shotScroll 0.5` 면
// 스크롤 화면을 그 높이(0 위 ~ 1 아래)에서 연다(언어별 레이아웃 점검용).
// `gift` 는 인앱 상품 심사 이미지용 — 선물 상품을 사는 화면.
// `-shotCurrency USD` 면 데모 데이터를 그 통화로 넣는다(언어권마다 그 나라 통화 · 세금으로 찍을 때).
enum ShotMode {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "shotMode") }
    static var sheet: String? { isOn ? UserDefaults.standard.string(forKey: "shotSheet") : nil }
    /// `-shotScroll 0.5` 의 높이. 시트는 바깥의 기준점을 물려받지 않으므로 시트 안에서도 이 값을 건다.
    static var scrollAnchor: UnitPoint? { isOn ? UnitPoint(x: 0, y: UserDefaults.standard.double(forKey: "shotScroll")) : nil }

    @MainActor
    static func apply(context: ModelContext, demoActive: Bool) {
        guard isOn else { return }
        // 언어마다 데모 자산 이름이 그 언어로 들어가도록 매번 새로 넣는다.
        if demoActive { try? DemoData.disable(context: context) }
        if let code = UserDefaults.standard.string(forKey: "shotCurrency") { Currency.current = Currency.named(code) }
        try? DemoData.enable(context: context)
        // `-shotTab 4` 는 예전 설정 탭 자리 — 지금은 대시보드 위에 설정 시트를 띄운다.
        let shotTab = UserDefaults.standard.integer(forKey: "shotTab")
        AppRouter.shared.selectedTab = shotTab > AppRouter.Tab.calc ? AppRouter.Tab.dashboard : shotTab
        AppRouter.shared.showSettings = shotTab > AppRouter.Tab.calc
        if sheet == "sell" { AppRouter.shared.showSellSignals = true }
    }
}

private struct ShotSheet: ViewModifier {
    @State private var shown = ["future", "mood", "import", "paywall", "gift", "takehome"].contains(ShotMode.sheet ?? "")
    @EnvironmentObject private var store: LeeoStore
    func body(content: Content) -> some View {
        content.defaultScrollAnchor(ShotMode.scrollAnchor)
        .sheet(isPresented: $shown) {
            Group {
            if ShotMode.sheet == "import" {
                ScreenshotImportView(startingSortOrder: 0)
            } else if ShotMode.sheet == "paywall" {
                ProPaywallView(lead: .investForecast)
            } else if ShotMode.sheet == "gift", let gift = store.gift {
                NavigationStack {
                    LeeoGiftView<FireTrackerSpec>(gift: gift, showsRedeemLink: false, onContactSupport: {})
                }
            } else if ShotMode.sheet == "takehome",
                      let c = TakeHome.country(saved: UserDefaults.standard.string(forKey: TakeHome.storageKey) ?? "") {
                // 세후 계산 근거 — `-sim.life.taxRegion DE` 로 나라를, `-sim.life.grossSalary 60000` 로 연봉을 준다.
                NavigationStack {
                    TakeHomeBasisView(country: c, gross: Double(UserDefaults.standard.string(forKey: "sim.life.grossSalary") ?? "")
                                      ?? Currency.current.sized(50_000_000))
                }
            } else {
                NavigationStack {
                    if ShotMode.sheet == "future" { FuturePreviewView() } else { FearGreedView() }
                }
            }
            }
            .defaultScrollAnchor(ShotMode.scrollAnchor)
        }
    }
}
#endif
