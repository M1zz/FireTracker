import SwiftUI
import SwiftData
import LocalAuthentication
import StoreKit
import UniformTypeIdentifiers
import LeeoKit

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsList: [FireSettings]
    @Query private var assets: [Asset]
    @Query private var snapshots: [NetWorthSnapshot]

    private var settings: FireSettings { settingsList.first ?? FireSettings() }

    // Biometric app lock (stored in UserDefaults, not synced asset data).
    @AppStorage("appLockEnabled") private var lockEnabled = false

    // 금액 표기 모드 — 끄면 억/만 단위(기본), 켜면 숫자(콤마)만.
    @AppStorage("amountNumbersOnly") private var amountNumbersOnly = false
    @AppStorage(MonthlyReminder.enabledKey) private var reminderOn = false


    // 자동 시세 API 키 — 부동산(공공데이터포털)만 사용자가 넣는다.
    // 국내 주식은 키 없이 Yahoo, 미국 주식은 앱 내장 Finnhub 키로 불러온다.
    // (예전 한국투자증권 칸은 실제로 쓰이지 않아 없앴다. 모델 필드는 마이그레이션 없이 남겨 둔다.)
    @State private var dataGoKey: String = ""

    // 데이터 백업 · 복원
    @State private var shareURL: URL?
    @State private var showShareSheet = false
    @State private var showImporter = false
    @State private var pendingRestoreURL: URL?
    @State private var showRestoreConfirm = false
    @State private var resultMessage: String?
    @State private var showResultAlert = false
    // load() 중에는 onChange→persist 연쇄 저장을 막는 가드.
    @State private var isLoading = false

    // 데모 데이터 토글 상태 — 내 데이터와 데모 데이터를 오간다.
    @AppStorage(DemoData.activeKey) private var demoActive = false
    /// 켜져 있을 때만 사용 통계 진입점이 보인다. 키 이름은 LeeoKit 과 같아야 한다.
    @AppStorage("dev.masterMode") private var isMasterMode = false

    @Environment(\.dismiss) private var dismiss

    // 퇴사각 Plus · Pro
    @EnvironmentObject private var pro: LeeoStore
    @State private var showPaywall = false
    @State private var showGraduation = false
    @State private var showManageSubscription = false
    @State private var showGiftSupport = false
    /// 개발자 모드 전용 — 권한 강제("unlock"/"lock"), 빈 값이면 정상 판정.
    @AppStorage(ProAccess.overrideKey) private var proOverride = ""
    @AppStorage(SyncManager.enabledKey) private var syncEnabled = false
    @State private var syncStatus = ""
    @State private var syncPaywall: ProFeature?

    var body: some View {
        NavigationStack {
            settingsForm
        }
    }

    private var settingsForm: some View {
        Form {
            proSection
            syncSection
            displaySection
            securitySection
            reminderSection
            apiSection
            backupSection
            if !bannerHasDemoToggle { demoSection }
            Section {
                LeeoSupportSection<FireTrackerSpec>()
                LeeoShareAppLink<FireTrackerSpec>()
                NavigationLink(LeeoRoadmapText.entry) { RoadmapScreen() }
                if isMasterMode {
                    NavigationLink {
                        LeeoUsageStatsView<FireTrackerSpec>()
                    } label: {
                        Label("사용 통계 (개발자)", systemImage: "chart.bar.xaxis")
                    }
                }
            } header: {
                Text("지원")
            }
            if isMasterMode {
                UsageDiagnosticsSection()
            }
        }
        .navigationTitle("설정")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("닫기", systemImage: "xmark") { dismiss() } }
        }
        .scrollIndicators(.hidden)
        .keyboardDismissable()
        .onAppear(perform: load)
        .onChange(of: dataGoKey) { persist() }
        .modifier(BackupRestoreModifiers(
            showShareSheet: $showShareSheet,
            shareURL: shareURL,
            showImporter: $showImporter,
            showRestoreConfirm: $showRestoreConfirm,
            showResultAlert: $showResultAlert,
            resultMessage: resultMessage,
            onImport: { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        pendingRestoreURL = url
                        showRestoreConfirm = true
                    }
                case .failure(let error):
                    show(message: String(localized: "파일을 열지 못했어요: \(error.localizedDescription)"))
                }
            },
            onRestore: { performRestore() },
            onCancelRestore: { pendingRestoreURL = nil }
        ))
    }

    // MARK: - iCloud 동기화

    private var syncSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { syncEnabled },
                set: { on in
                    if on && !pro.access.allows(ProFeature.iCloudSync.rawValue) {
                        AppUsage.log(.paywallShown)
                        syncPaywall = .iCloudSync
                        return
                    }
                    syncEnabled = on
                }
            )) {
                HStack(spacing: 6) {
                    Label("iCloud 동기화", systemImage: "icloud.fill")
                        .font(.body)
                    if !pro.access.allows(ProFeature.iCloudSync.rawValue) {
                        Image(systemName: "lock.fill")
                            .font(.body)
                            .foregroundStyle(Theme.accentText)
                    }
                }
            }
            .tint(Theme.accent)
            .disabled(demoActive)
            if syncEnabled != SyncManager.activeThisLaunch {
                Text(syncEnabled
                     ? "앱을 완전히 닫았다가 다시 열면 동기화가 시작돼요."
                     : "앱을 완전히 닫았다가 다시 열면 이 기기에만 저장돼요.")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.accentText)
            } else if SyncManager.activeThisLaunch {
                Text(syncStatus)
                    .font(.body)
                    .foregroundStyle(Theme.textSecond)
            }
            if syncEnabled, !SyncManager.activeThisLaunch,
               UserDefaults.standard.string(forKey: SyncManager.lastErrorKey) != nil {
                Text("지난번에 iCloud에 연결하지 못해 이 기기 저장소로 열었어요. iCloud 로그인을 확인해 주세요.")
                    .font(.body)
                    .foregroundStyle(Theme.negative)
            }
        } header: {
            Text("동기화")
        } footer: {
            Text("같은 Apple 계정의 아이폰·아이패드에서 자산과 기록을 함께 봐요. 처음 켤 때는 데이터가 있는 기기에서 먼저 켜고, 다른 기기는 비어 있는 상태에서 켜야 자산이 두 벌로 생기지 않아요.")
                .font(.body)
        }
        .task { syncStatus = await SyncManager.accountStatusText() }
        .proPaywall($syncPaywall)
    }

    // MARK: - 퇴사각 Plus · Pro

    // 요금제 · 내 회원 카드 · 응원 · 선물을 한 칸에. 줄마다 아이콘 · 이름 · 오른쪽 값으로 같은 모양을 쓴다
    // (설정의 다른 줄처럼 — 예전처럼 주황 글자 단추를 늘어놓지 않는다).
    private var proSection: some View {
        Section {
            Button { showPaywall = true } label: {
                LabeledContent {
                    HStack(spacing: 6) {
                        if let owned = pro.ownedTier {
                            Label(owned == .pro ? "Pro" : "Plus", systemImage: "checkmark.seal.fill")
                                .labelStyle(.titleAndIcon)
                                .foregroundStyle(Theme.positive)
                        }
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                } label: {
                    Label("퇴사각 Plus · Pro", systemImage: "flame.fill")
                }
            }
            .tint(Theme.textPrimary)
            if pro.ownedTier == .plus {
                Button { showPaywall = true } label: {
                    Label("Pro로 올리기", systemImage: "arrow.up.circle")
                }
            }
            // 구독 중인 사람: 구독 관리 아래에 '평생으로 바꾸기'를 늘 둔다.
            if pro.subscribedOnly {
                Button { showManageSubscription = true } label: {
                    Label("구독 관리", systemImage: "calendar.badge.clock")
                }
                Button {
                    Task {
                        let yearly = await LeeoGraduation.currentSubscription(among: ProAccess.yearlyIDs)
                        // 연 구독은 졸업가로, 주 · 월 구독은 페이월의 평생으로.
                        if yearly != nil, pro.product(ProAccess.graduateID) != nil {
                            showGraduation = true
                        } else {
                            showPaywall = true
                        }
                    }
                } label: {
                    Label(LeeoLadderText.switchToLifetimeEntry, systemImage: "infinity")
                }
            }
            // 내 회원 카드: 요금제 · 응원 중 높은 쪽의 등급. 등급이 있을 때만 선다.
            LeeoMemberCardRow<FireTrackerSpec>()
            // 개발자 응원하기(팁): 낸 사람에게는 후원 단계 배지가 선다. 상품이 App Store 에서 와야 선다.
            if let tipJar = pro.tipJar {
                LeeoTipJarLink<FireTrackerSpec>(tipJar: tipJar)
            }
            // 선물은 Pro 평생을 연다. 상품이 App Store 에서 와야 줄이 선다.
            if let gift = pro.gift, let last = pro.gifts.last {
                GiftRows(gift: gift, last: last, gifts: pro.gifts, hasPro: pro.ownedTier == .pro,
                         onContactSupport: { showGiftSupport = true })
            }
            if pro.ownedTier == nil {
                Button {
                    Task {
                        await pro.restore()
                        show(message: pro.ownedTier != nil
                             ? String(localized: "구매를 복원했어요.")
                             : String(localized: "복원할 구매가 없어요."))
                    }
                } label: {
                    HStack {
                        Label("구매 복원", systemImage: "arrow.clockwise")
                        Spacer()
                        if pro.isRestoring { ProgressView() }
                    }
                }
                .disabled(pro.isRestoring)
            }
            if isMasterMode {
                Picker("권한 강제 (개발자)", selection: $proOverride) {
                    Text("정상").tag("")
                    Text("해제").tag("unlock")
                    Text("잠금").tag("lock")
                }
                .onChange(of: proOverride) { _, _ in pro.objectWillChange.send() }
            }
        } header: {
            Text(LeeoTipText.planSection)
        } footer: {
            if pro.isGrandfathered {
                Text("퇴사각 Pro · 먼저 사 주신 분께 평생")
            } else if pro.ownedTier == nil {
                Text("내 퇴사 날짜는 무료로. 더 깊이 파고들 도구를 연 구독이나 평생으로 고르세요.")
            }
        }
        .sheet(isPresented: $showGiftSupport) {
            NavigationStack {
                LeeoFeedbackView<FireTrackerSpec>(initialType: .bug, extraInfo: pro.gifts.flatMap(\.supportLines),
                                                  initialCategory: .purchase)
            }
        }
        .sheet(isPresented: $showPaywall) {
            ProPaywallView(lead: nil)
                .environmentObject(pro)
        }
        .sheet(isPresented: $showGraduation) {
            LeeoGraduationOfferView(graduate: pro.product(ProAccess.graduateID)) {
                await pro.refreshEntitlements()
            }
            .leeoStyle(ProAccess.style)
            .onAppear { LeeoGraduation.markOffered() }
        }
        .manageSubscriptionsSheet(isPresented: $showManageSubscription)
    }

    /// 표기 통화 — 설정(iCloud · 백업에 실리는 원본)에 적는다. 화면은 RootView 가 다시 그린다.
    private var currencyChoice: Binding<String> {
        Binding(get: { settings.currencyCode },
                set: { code in
                    guard let s = settingsList.first else { return }
                    s.use(Currency.named(code))
                    context.saveReporting(String(localized: "설정"))
                })
    }

    @ViewBuilder
    private var displaySection: some View {
        Section {
            Toggle(isOn: $amountNumbersOnly) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("금액을 숫자로만 표시")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                    Group {
                        if Currency.current.isKRW {
                            Text(amountNumbersOnly ? "예: 600,000,000원" : "예: 6억원 (억·만 단위)")
                        } else {
                            Text(verbatim: Fmt.money(Currency.current.sized(600_000_000)))
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecond)
                }
            }
            .tint(Theme.accent)
            Picker(selection: currencyChoice) {
                ForEach(Currency.all) { c in
                    Text(verbatim: c.label).tag(c.code)
                }
            } label: {
                Text("통화")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
            }
            .tint(Theme.accentText)
            // 데모의 통화를 바꿔도 데모를 끄면 사라진다 — 헷갈리지 않게 막아 둔다.
            .disabled(demoActive)
        } header: {
            Text("표시")
        } footer: {
            Text("통화를 바꿔도 적어 둔 금액은 환산되지 않아요. 숫자는 그대로이고 단위만 바뀝니다. 시세 자동 종목만 새 통화로 다시 계산돼요.")
        }
    }

    @ViewBuilder
    private var securitySection: some View {
        Section {
            Toggle(isOn: $lockEnabled) {
                Text("앱 잠금")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
            }
            .tint(Theme.accent)
        } header: {
            Text("보안")
        } footer: {
            Text("켜면 앱을 열거나 다시 돌아올 때마다 \(biometryName)(또는 기기 암호)로 인증해야 자산이 보입니다. 앱을 전환할 때도 화면이 가려져요.")
                .font(.caption)
                .foregroundStyle(Theme.textSecond)
        }
    }

    // 매달 1일 아침 알림 — 켤 때 권한을 묻는다. 거절하면 토글은 다시 꺼진다.
    private var reminderSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { reminderOn },
                set: { on in
                    if on {
                        Task {
                            let summary = FireSummary.load()
                                ?? FireSummary(progress: 0, goalConfigured: false, locked: lockEnabled, updatedAt: Date())
                            reminderOn = await MonthlyReminder.enable(summary: summary)
                            if !reminderOn {
                                show(message: String(localized: "알림 권한이 꺼져 있어요. 설정 앱 ▸ 알림 ▸ 퇴사각에서 켤 수 있어요."))
                            }
                        }
                    } else {
                        MonthlyReminder.disable()
                        reminderOn = false
                    }
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("매달 퇴사각 알림")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                    Text("매달 1일 오전 9시")
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecond)
                }
            }
            .tint(Theme.accent)
        } header: {
            Text("알림")
        } footer: {
            Text("지금 속도면 언제 그만둘 수 있는지 한 달에 한 번 알려 드려요. 앱 잠금을 켜 두면 알림에도 숫자를 보여 주지 않아요.")
                .font(.caption)
                .foregroundStyle(Theme.textSecond)
        }
    }

    @ViewBuilder
    private var apiSection: some View {
        Section {
            apiField(title: String(localized: "공공데이터포털 서비스키"),
                     hint: String(localized: "‘일반 인증키(Decoding)’를 붙여 넣기"),
                     text: $dataGoKey)
            // 정확한 데이터셋 주소는 바뀔 수 있어 검색 결과로 보낸다.
            Link(destination: URL(string: "https://www.data.go.kr/tcs/dss/selectDataSetList.do?keyword=%EC%95%84%ED%8C%8C%ED%8A%B8%20%EB%A7%A4%EB%A7%A4%20%EC%8B%A4%EA%B1%B0%EB%9E%98%EA%B0%80")!) {
                Label("공공데이터포털에서 ‘아파트 매매 실거래가’ 신청하기", systemImage: "arrow.up.right.square")
                    .font(.subheadline)
                    .foregroundStyle(Theme.accentText)
            }
        } header: {
            Text("아파트 시세 자동 (선택)")
        } footer: {
            Text("국내·미국 주식, 암호화폐, 환율은 아무것도 넣지 않아도 시세를 자동으로 불러와요. 이 키는 아파트 시세를 자동으로 받고 싶을 때만 필요해요(국토교통부 실거래가, 무료).")
                .font(.caption)
                .foregroundStyle(Theme.textSecond)
        }
    }

    // MARK: - 백업 · 복원 UI

    @ViewBuilder
    private var backupSection: some View {
        Section {
            Button {
                exportBackup()
            } label: {
                Label("백업 파일 내보내기", systemImage: "square.and.arrow.up")
                    .foregroundStyle(Theme.accentText)
            }

            Button {
                showImporter = true
            } label: {
                Label("백업 파일에서 복원", systemImage: "square.and.arrow.down")
                    .foregroundStyle(Theme.accentText)
            }

            NavigationLink {
                AutoBackupListView(onRestore: { url in
                    pendingRestoreURL = url
                    showRestoreConfirm = true
                })
            } label: {
                Label("자동 백업에서 복원", systemImage: "clock.arrow.circlepath")
                    .foregroundStyle(Theme.textPrimary)
            }
        } header: {
            Text("데이터 백업 · 복원")
        } footer: {
            Text("‘내보내기’로 만든 백업 파일엔 API 키가 들어가지 않아요(공유해도 안전하게). 이 백업 파일을 파일 앱·iCloud Drive에 저장하거나 메일로 보내두면 기기를 바꿔도 그대로 복원할 수 있어요. 앱은 켜질 때마다 자동으로 최근 \(BackupManager.maxAutoBackups)개의 백업을 기기에 보관합니다.")
                .font(.caption)
                .foregroundStyle(Theme.textSecond)
        }
    }

    // MARK: - 데모 데이터

    // 가상 인물(36세 직장인)의 데이터와 내 데이터를 토글로 오간다. 켜면 지금
    // 데이터가 스태시 파일에 보관되고, 끄면 그대로 돌아오므로 확인이 필요 없다.
    // 맨 위 데모 배너(RootView.showDemoBanner)가 떠 있으면 같은 토글이 거기 있으니 이 칸은 두지 않는다.
    private var bannerHasDemoToggle: Bool {
        demoActive || (!SyncManager.activeThisLaunch && assets.isEmpty && snapshots.isEmpty)
    }

    private var demoSection: some View {
        Section {
            Toggle(isOn: demoToggleBinding) {
                Label("데모 데이터", systemImage: "sparkles")
            }
            .tint(Theme.accent)
            // 데모는 실데이터를 지웠다 되돌리는 방식이라 동기화 중엔 다른 기기까지 지워진다.
            .disabled(SyncManager.activeThisLaunch && !demoActive)
            if SyncManager.activeThisLaunch && !demoActive {
                Text("iCloud 동기화 중에는 데모 데이터를 켤 수 없어요.")
                    .font(.body)
                    .foregroundStyle(Theme.textSecond)
            }
        } header: {
            Text("둘러보기")
        } footer: {
            Text(demoActive
                 ? "끄면 원래 내 데이터로 그대로 돌아갑니다. 데모에서 바꾼 내용은 저장되지 않아요."
                 : "켜면 내 데이터는 안전하게 보관되고, 가상 인물(36세 직장인, 55세 은퇴 목표)의 자산·9개월 기록으로 자산·추이·계산·대시보드를 둘러볼 수 있어요. 끄면 내 데이터가 그대로 돌아옵니다.")
        }
    }

    private var demoToggleBinding: Binding<Bool> {
        Binding(
            get: { demoActive },
            set: { on in
                if on { enableDemo() } else { disableDemo() }
            }
        )
    }

    private func enableDemo() {
        do {
            try DemoData.enable(context: context)
            load()   // 화면 입력칸도 데모 설정값으로 새로고침. 켜졌다는 것은 맨 위 배너가 말한다.
        } catch {
            show(message: String(localized: "데모 데이터를 넣지 못했어요: \(error.localizedDescription)"))
        }
    }

    private func disableDemo() {
        do {
            try DemoData.disable(context: context)
            load()
            show(message: String(localized: "내 데이터로 돌아왔어요."))
        } catch {
            show(message: String(localized: "데이터를 되돌리지 못했어요: \(error.localizedDescription)"))
        }
    }

    private func exportBackup() {
        do {
            shareURL = try BackupManager.exportFileURL(context: context)
            showShareSheet = true
            AppUsage.log(.backupExported)
        } catch {
            show(message: String(localized: "백업 파일을 만들지 못했어요: \(error.localizedDescription)"))
        }
    }

    private func performRestore() {
        guard let url = pendingRestoreURL else { return }
        defer { pendingRestoreURL = nil }
        // 보안 스코프 리소스(파일 앱에서 고른 파일)는 접근 권한을 열어야 한다.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            try BackupManager.restore(fromFileAt: url, context: context)
            load()   // 화면의 입력칸도 복원된 설정값으로 새로고침.
            AppUsage.log(.backupRestored)
            show(message: String(localized: "복원을 완료했어요. 모든 자산·기록·설정이 백업 시점으로 돌아왔습니다."))
        } catch {
            show(message: String(localized: "복원에 실패했어요: \(error.localizedDescription)"))
        }
    }

    private func show(message: String) {
        resultMessage = message
        showResultAlert = true
    }

    // A labelled secure entry styled as an obvious input box.
    @ViewBuilder
    private func apiField(title: String, hint: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                if !text.wrappedValue.isEmpty {
                    Label("입력됨", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Theme.positive)
                        .font(.caption2)
                }
            }
            HStack(spacing: 6) {
                SecureField(hint, text: text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.footnote, design: .monospaced))
                Image(systemName: "pencil")
                    .font(.caption)
                    .foregroundStyle(Theme.accentText)
            }
            .inputBox()
        }
        .padding(.vertical, 4)
    }

    // The biometry available on this device, for accurate labels.
    /// LAContext 는 물을 때마다 시스템과 동기로 왕복한다. 화면을 그릴 때마다 물으면 메인이 막힐 수 있어
    /// (세끼 1.2.2 가 같은 자리에서 워치독에 죽었다) 앱이 켜진 동안 한 번만 묻는다.
    private static let deviceBiometryType: LABiometryType = {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
        return ctx.biometryType
    }()
    private var biometryType: LABiometryType { Self.deviceBiometryType }
    private var biometryName: String {
        switch biometryType {
        case .faceID:  return "Face ID"
        case .touchID: return "Touch ID"
        default:       return String(localized: "기기 암호")
        }
    }

    private func load() {
        // load()가 @State를 채우면 onChange→persist()가 연쇄로 불린다. 로딩 중에는
        // 저장을 막아, 복원 직후 막 지워진 설정 객체에 되쓰는 사고를 방지.
        isLoading = true
        defer { DispatchQueue.main.async { isLoading = false } }
        // @Query는 복원 직후 갱신이 한 박자 늦을 수 있어, 스토어에서 직접 최신값을 읽는다.
        let settings = (try? context.fetch(FetchDescriptor<FireSettings>()))?.first ?? settingsList.first ?? FireSettings()
        dataGoKey = settings.dataGoKey
    }

    private func persist() {
        // load()로 인한 @State 변경에는 저장하지 않는다(복원 안전).
        guard !isLoading else { return }
        // Materialize the settings row on first edit so keys survive relaunch.
        let target: FireSettings
        if let existing = settingsList.first {
            target = existing
        } else {
            target = FireSettings()
            context.insert(target)
        }
        target.dataGoKey = dataGoKey
        context.saveReporting(String(localized: "API 키"))
    }
}

// MARK: - 프로 선물

/// 프로 선물 보내기 · 선물 코드 넣기. '퇴사각 프로' 칸 바로 아래에 선다(보이는 조건도 같다).
/// 받는 사람은 퇴사각 프로를 산 것과 같아진다(`FireTrackerSpec.monetization` 의 `gift`).
///
/// ⚠️ 상품이 App Store 에서 와야 줄이 선다(`isAvailable`) — 상품을 만들기 전에 빌드가 나가도 눌러도 안 되는 줄은 없다.
///    단, 이미 결제했거나 주고받은 선물이 있는 사람에게는 늘 보인다(코드를 다시 보거나 문의까지 갈 길이 있어야 한다).
/// ⚠️ 문구는 LeeoKit 카탈로그(`LeeoGiftText`)에 24개 언어로 이미 있다.
/// 보내는 선물은 Pro 평생과 구독(Plus · Pro 1개월 · 1년)을 한 화면에서 고른다(`LeeoGiftPickerView`).
/// ⚠️ 선물 엔진은 따로 관찰한다 — 상품은 앱이 뜬 뒤에 오는데 그 변화가 `LeeoStore` 로 전해지지 않는다.
///    첫 선물과 마지막 선물을 지켜본다. 상품은 적힌 순서대로 불러오므로 마지막이 오면 다 온 것이다.
private struct GiftRows: View {
    @ObservedObject var gift: LeeoGiftStore
    @ObservedObject var last: LeeoGiftStore
    let gifts: [LeeoGiftStore]
    let hasPro: Bool
    /// 선물이 안 되면 결제 번호·코드를 붙여 문의하게 한다 — 막힌 사람을 놓치지 않게.
    let onContactSupport: () -> Void

    /// 보낼 수 있는 선물, 싼 것부터: Plus 1개월 · 1년, Pro 1개월 · 1년 · 평생. 처음 골라 둔 줄은 맨 끝(Pro 평생)이다.
    private var senders: [LeeoGiftStore] {
        let terms: [LeeoGiftTerm] = [.month, .year, .lifetime]
        func rank(_ gift: LeeoGiftStore) -> Int {
            (gift.config.tierName == "Plus" ? 0 : 10) + (terms.firstIndex(of: gift.config.term) ?? 0)
        }
        return gifts
            .filter { $0.isAvailable || $0.pendingCount > 0 || !$0.sentGifts.isEmpty }
            .sorted { rank($0) < rank($1) }
    }

    var body: some View {
        let senders = self.senders
        if !senders.isEmpty || gift.redeemed != nil {
            if !senders.isEmpty {
                NavigationLink {
                    LeeoGiftPickerView<FireTrackerSpec>(gifts: senders, showsRedeemLink: false,
                                                        onContactSupport: onContactSupport)
                        .toolbar(.visible, for: .navigationBar)
                } label: {
                    Label(LeeoGiftText.sendEntry, systemImage: "gift.fill")
                }
            }
            // 이미 프로인 사람은 받을 것이 없다 — 받은 적이 있으면 그 기록을 볼 수 있게만 남긴다.
            if !hasPro || gift.redeemed != nil {
                NavigationLink {
                    LeeoGiftRedeemView<FireTrackerSpec>(gift: gift, onContactSupport: onContactSupport)
                        .toolbar(.visible, for: .navigationBar)
                } label: {
                    Label(LeeoGiftText.redeemEntry, systemImage: "giftcard")
                }
            }
        }
    }
}

// 백업·복원 관련 시트/임포터/다이얼로그/알림을 한 묶음으로 — body 타입 체크 분리.
private struct BackupRestoreModifiers: ViewModifier {
    @Binding var showShareSheet: Bool
    let shareURL: URL?
    @Binding var showImporter: Bool
    @Binding var showRestoreConfirm: Bool
    @Binding var showResultAlert: Bool
    let resultMessage: String?
    let onImport: (Result<[URL], Error>) -> Void
    let onRestore: () -> Void
    let onCancelRestore: () -> Void

    func body(content: Content) -> some View {
        content
            #if os(macOS)
            // 맥은 저장 위치를 고르는 창으로 백업 파일을 내보낸다.
            .onChange(of: showShareSheet) { _, shown in
                guard shown, let shareURL else { return }
                showShareSheet = false
                let panel = NSSavePanel()
                panel.nameFieldStringValue = shareURL.lastPathComponent
                panel.allowedContentTypes = [.json]
                guard panel.runModal() == .OK, let target = panel.url else { return }
                try? FileManager.default.removeItem(at: target)
                try? FileManager.default.copyItem(at: shareURL, to: target)
            }
            #else
            .sheet(isPresented: $showShareSheet) {
                if let shareURL { ShareSheet(items: [shareURL]) }
            }
            #endif
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.json],
                          allowsMultipleSelection: false,
                          onCompletion: onImport)
            .confirmationDialog("이 백업으로 복원할까요?",
                                isPresented: $showRestoreConfirm,
                                titleVisibility: .visible) {
                Button("복원하기", role: .destructive, action: onRestore)
                Button("취소", role: .cancel, action: onCancelRestore)
            } message: {
                Text("지금 입력된 모든 자산·기록·설정이 백업 시점으로 교체됩니다. 지금 상태는 ‘자동 백업 ▸ 복원 직전 상태’로 남겨 두니, 잘못 골랐다면 거기서 되돌릴 수 있어요.")
            }
            .alert("백업 · 복원", isPresented: $showResultAlert) {
                Button("확인", role: .cancel) {}
            } message: {
                Text(resultMessage ?? "")
            }
    }
}

#if canImport(UIKit)
// 시스템 공유 시트 — 백업 파일을 파일 앱·iCloud·메일 등 어디로든 저장/전송.
private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif

// 기기에 보관된 자동 백업 목록 — 날짜를 골라 그 시점으로 복원.
private struct AutoBackupListView: View {
    let onRestore: (URL) -> Void
    @State private var files: [BackupManager.BackupFile] = []

    private var dateFormatter: DateFormatter {
        let f = DateFormatter()
        f.calendar = .gregorian
        f.setLocalizedDateFormatFromTemplate("yyyyMMMdEjmm")
        return f
    }

    var body: some View {
        List {
            if files.isEmpty {
                Text("아직 자동 백업이 없어요. 앱을 켤 때마다 자동으로 백업이 쌓입니다.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecond)
            } else {
                Section {
                    ForEach(files) { file in
                        Button {
                            onRestore(file.url)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(dateFormatter.string(from: file.createdAt))
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.textPrimary)
                                    Text(BackupManager.kindLabel(file))
                                        .font(.caption2)
                                        .foregroundStyle(Theme.textSecond)
                                }
                                Spacer()
                                Image(systemName: "arrow.counterclockwise")
                                    .foregroundStyle(Theme.accentText)
                            }
                        }
                    }
                } footer: {
                    Text("가장 최근 백업이 맨 위예요. 복원하면 현재 데이터가 그 시점으로 교체되고, 바로 전 상태는 ‘복원 직전 상태’로 이 목록에 남습니다.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecond)
                }
            }
        }
        .navigationTitle("자동 백업")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { files = BackupManager.listBackups() }
    }
}
