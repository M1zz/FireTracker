import SwiftUI
import SwiftData
import AppIntents
import TipKit
import LeeoKit
import UserNotifications

@main
struct FireTrackerApp: App {
    @Environment(\.scenePhase) private var scenePhase
    // 퇴사각 Plus · Pro 권한 — 앱 전역에서 하나. 구매·복원·환불이 어느 화면에서든 바로 반영된다.
    @StateObject private var proStore = ProAccess.makeStore()
    /// 할인 배너에서 연 페이월
    @State private var showsSalePaywall = false

    init() {
        // 계약(FireTrackerSpec)에 선언한 것들을 실제로 켠다 — 사용량 기록, 크래시·행 진단,
        // DEBUG 프리플라이트. 사용현황 스냅샷만 여기서 끄고 앱이 직접 보낸다(AppUsage):
        // 이 앱만의 지표(자산 수·기록 수 등)를 함께 실어야 해서다.
        LeeoKit.bootstrap(FireTrackerSpec.self, usageReporting: false)
        // 앱을 보는 중에 매도 알림이 와도 배너로 보이게.
        UNUserNotificationCenter.current().delegate = ForegroundNotificationPresenter.shared
        // 세그먼트 폭을 글자 길이에 맞춰 나눈다 — 긴 언어에서 한 칸만 '…'로 잘리지 않게.
        #if canImport(UIKit)
        UISegmentedControl.appearance().apportionsSegmentWidthsByContent = true
        #endif
        // 저장소는 bootstrap(백업 금고: 예약된 복원 · 업데이트 직전 백업) 뒤에 연다.
        // 프로퍼티 초기값으로 두면 init 보다 먼저 열린다.
        sharedModelContainer = Self.makeModelContainer()
        // 무료 전환 빌드를 처음 켤 때 이미 자산이 있었는지 — 오프라인에서 앱값을 낸 분을 알아보는 길.
        ProAccess.noteExistingData(sharedModelContainer)
        // Siri 인텐트가 같은 저장소를 읽게 한다 (→ FireIntents.swift)
        let container = sharedModelContainer
        AppDependencyManager.shared.add(dependency: container)
    }

    let sharedModelContainer: ModelContainer

    private static func makeModelContainer() -> ModelContainer {
        let schema = Schema([
            FireSettings.self,
            NetWorthSnapshot.self,
            AssetEntry.self,
            Asset.self,
            AssetDetail.self,
            AssetTrade.self,
            SavedCalc.self
        ])
        // 기기 저장소가 기본이고, 퇴사각 프로의 iCloud 동기화를 켜면 앱 전용 CloudKit 컨테이너로
        // 미러링한다. 실패하면 기기 저장소로 돌아가 앱이 죽지 않는다(SyncManager).
        return SyncManager.makeContainer(schema: schema)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // 날짜는 양력으로 보인다 — 사우디 기기의 기본 달력(히즈라력)과 앱의 연도 계산이 어긋나지 않게.
                // 그래프 축의 달 이름은 locale 의 달력을 따르므로 locale 에도 양력을 넣는다.
                .environment(\.locale, .gregorian)
                .environment(\.calendar, .gregorian)
                // 개발자가 보낸 의견에 답장하면, 앱이 앞으로 올 때 답장을 시트로 보여 준다 (LeeoKit).
                .leeoFeedbackReplyNotice(FireTrackerSpec.self)
                .leeoStoreFallbackNotice()
                // 창 크기로 접힘을 재서 아래로 흘린다. 시트 · 알림창도 접힌 선을 비킨다 (LeeoKit Fold).
                .foldAware()
                .task {
                    // Show occasional tips (e.g. "다른 자산은 없나요?"), at most weekly.
                    try? Tips.configure([
                        .displayFrequency(.weekly),
                        .datastoreLocation(.applicationDefault)
                    ])
                    // 4단계 — 마지막으로 만족점을 점검한 지 1년이 지났으면 재점검 팁을 깨운다.
                    ReflectionState.refreshReviewDue()
                    // 앱이 켜질 때마다 로컬 자동 백업을 남긴다 — 실수로 데이터를
                    // 지워도 직전 상태로 복구할 수 있는 안전망.
                    BackupManager.autoBackup(context: sharedModelContainer.mainContext)
                }
                .leeoSatisfactionCheck(FireTrackerSpec.self)
                .proMoments()
                // 할인 기간이면 앱을 연 뒤 한 번 할인 배너를 띄운다. 단추는 요금제를 연다 (LeeoKit).
                .leeoSaleBanner { showsSalePaywall = true }
                .sheet(isPresented: $showsSalePaywall) { ProPaywallView(lead: nil, source: "saleBanner").environmentObject(proStore) }
                .environmentObject(proStore)
                #if os(macOS)
                // 맥의 기본 모양(두 단 폼 · 테두리 단추 · 체크 상자)을 아이폰 · 아이패드와 같은 모양으로.
                // 앱 맨 바깥에 걸어 시트 안까지 같게.
                .formStyle(.grouped)
                .buttonStyle(.borderless)
                .toggleStyle(.switch)
                #endif
        }
        .modelContainer(sharedModelContainer)
        #if os(macOS)
        // 넓은 창 — 왼쪽 탭과 오른쪽 대시보드가 나란히 선다(RootView 의 wideSplit).
        .defaultSize(width: 1200, height: 820)
        #endif
        .commands { FireCommands() }
        // 포그라운드로 돌아올 때마다 사용 스냅샷을 다시 시도한다.
        //
        // 콜드 런치 때 한 번만 보내면, 그 순간 iCloud가 준비 안 된 사람(로그인 전,
        // 비행기 모드, 네트워크 없음)은 그 세션이 통째로 유실되고 다음 콜드 런치까지
        // 기다린다. 앱을 백그라운드에 두고 며칠씩 쓰는 사람은 그동안 허브에서
        // 활성으로 잡히지 않는다 — lastActiveAt 이 곧 활성 사용자 기준이기 때문.
        // 전송량은 LeeoKit이 12시간 쓰로틀로 막아 주므로 여기선 부담 없이 부른다.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                AppUsage.reportSnapshot()
                // 돌아올 때마다(15분 쓰로틀) 매도 원칙을 건 종목의 시세를 확인한다.
                Task { await SellWatch.checkPrices(container: sharedModelContainer) }
            }
            // 쉬는 동안에도 확인하도록 다음 백그라운드 갱신을 부탁해 둔다.
            if phase == .background { SellWatch.scheduleBackgroundCheck() }
            // 열 때와 뒤로 보낼 때 Spotlight 의 자산을 지금 것에 맞춘다.
            if phase != .inactive { Task { await AssetLibrary.reindex(sharedModelContainer) } }
        }
        // iOS 가 깨워 주면 시세를 확인하고, 다음 번을 다시 부탁한다.
        #if !os(macOS)
        .backgroundTask(.appRefresh(SellWatch.taskID)) {
            await SellWatch.checkPrices(container: sharedModelContainer, force: true)
            SellWatch.scheduleBackgroundCheck()
        }
        #endif
    }
}

/// 키보드로 빠르게 — 메뉴 막대(맥) · ⌘ 길게 누르기(아이패드)에 보인다.
struct FireCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("잔액 입력") { AppRouter.shared.showBalanceEntry = true }
                .keyboardShortcut("n", modifiers: .command)
            Button("자산 추가") {
                AppRouter.shared.selectedTab = AppRouter.Tab.assets
                AppRouter.shared.addAssetRequested = true
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
        }
        CommandGroup(before: .toolbar) {
            tab("대시보드", AppRouter.Tab.dashboard, key: "1")
            tab("자산", AppRouter.Tab.assets, key: "2")
            tab("여정", AppRouter.Tab.journey, key: "3")
            tab("계산", AppRouter.Tab.calc, key: "4")
            Button("설정") { AppRouter.shared.showSettings = true }
                .keyboardShortcut(",", modifiers: .command)
            Divider()
        }
    }

    private func tab(_ title: LocalizedStringKey, _ index: Int, key: KeyEquivalent) -> some View {
        Button(title) { AppRouter.shared.selectedTab = index }
            .keyboardShortcut(key, modifiers: .command)
    }
}

#if os(macOS)
/// 맥의 `Form` 은 기본이 두 단(왼쪽 이름 | 오른쪽 칸)이라 긴 이름이 창 왼쪽에서 잘리고 절 제목이 붙어 보였다.
/// 앱 바깥에 건 `.formStyle(.grouped)` 는 시트 안까지 내려가지 않는다 — 이 앱의 모든 폼을 아이폰과 같은 묶음 모양으로.
struct Form<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { SwiftUI.Form { content }.formStyle(.grouped) }
}
#endif
