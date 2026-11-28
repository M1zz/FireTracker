import SwiftUI
import SwiftData
import Charts
import TipKit
import PhotosUI
import Vision
import ImageIO
import UniformTypeIdentifiers
import LeeoKit

// Occasional nudge to capture assets the user may have forgotten.
struct OtherAssetsTip: Tip {
    var title: Text { Text("다른 자산은 없나요?") }
    var message: Text? {
        Text("연금·자동차·비상금·코인·보험·전세보증금 등 빠뜨린 자산이 있다면 추가해보세요.")
    }
    var image: Image? { Image(systemName: "lightbulb.fill") }
}

// The asset catalog — the user first lists up what they own here, then enters
// the scale of each holding in detail. Recording the catalog at a point in
// time produces a NetWorthSnapshot, which the dashboard/trend screens chart.
struct AssetsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Asset.sortOrder) private var assets: [Asset]
    @Query private var settingsList: [FireSettings]
    @EnvironmentObject private var refresher: RefreshManager
    @EnvironmentObject private var pro: LeeoStore
    @State private var paywallFeature: ProFeature?
    @State private var editing: Asset?
    // 스와이프로 지우기 전에 한 번 묻는다 — 지운 자산은 되돌릴 수 없다.
    @State private var pendingDelete: [Asset] = []
    #if !os(macOS)
    @State private var editMode: EditMode = .inactive
    #endif
    @State private var showingNew = false
    @State private var showingImport = false
    @State private var showingSellSignals = false
    @State private var showingFearGreed = false
    @State private var showingBreakdown = false
    @State private var totalMode: AssetTotalMode = .gross
    // 자산 구성 도넛에서 탭으로 선택된 조각(각도값).
    @State private var selectedSlice: Double?
    // 새 자산을 어떤 카테고리로 추가할지 — 카테고리별 ‘+ 종목 추가’가 미리 채운다.
    @State private var newClass: AssetClass = .stocks
    @State private var newCustomLabel = ""
    @State private var newLockedClass = false
    @State private var newClassTotal: Double = 0
    // 카테고리 선택 시트 → 닫힌 뒤 그 카테고리 고정 에디터로 이어줌.
    @State private var showingCategoryPicker = false
    @State private var pendingCategory: (cls: AssetClass, label: String)?
    // 접힌 카테고리 그룹 id들. 비어 있으면 전부 펼침(기본).
    @State private var collapsedGroups: Set<String> = []
    // 그룹 안 순서를 사용자가 정하게 된 뒤 한 번만 — 예전의 금액 순을 번호로 옮겨 둔다.
    @AppStorage("assets.orderSeeded") private var orderSeeded = false

    private let otherAssetsTip = OtherAssetsTip()

    private var total: Double { assets.reduce(0) { $0 + $1.netValue } }
    private var liquidTotal: Double { assets.reduce(0) { $0 + $1.liquidValue } }
    private var lockedTotal: Double { total - liquidTotal }
    private var settings: FireSettings { settingsList.first ?? FireSettings() }
    private var monthlyIncome: Double {
        assets.reduce(0) { $0 + $1.effectiveMonthlyIncome }
    }
    private var totalDebtCost: Double { assets.reduce(0) { $0 + $1.monthlyDebtCost } }
    private var totalGain: Double { assets.reduce(0) { $0 + $1.gain } }

    // 수동 새로고침 — 자동 시세 자산의 평가액과 주식·ETF 배당률을 즉시 최신화.
    private func refreshNow() {
        AppUsage.log(.priceRefreshed)
        Task { await refresher.refresh(assets: assets, settings: settings, context: context) }
    }

    // 패시브 인컴 한 줄 — 어떤 자산이 어떤 종류(배당·월세·이자…)로 월 얼마를 내는지.
    private struct IncomeLine: Identifiable {
        let id: String
        let name: String
        let kind: String
        let monthly: Double
        let note: String        // 배당률·근거 설명
    }

    // 수입을 내는 자산 + 설정의 수동 배당을, 월 금액 큰 순으로.
    private var incomeLines: [IncomeLine] {
        var lines: [IncomeLine] = assets
            .filter { !$0.isDebt && $0.effectiveMonthlyIncome > 0 }
            .map { a in
                let note: String
                if a.monthlyIncome > 0 {
                    note = String(localized: "직접 입력")
                } else if a.annualYieldPct > 0 {
                    note = String(localized: "연 \(Fmt.trimNumber(a.annualYieldPct))% · 평가액 기준")
                } else {
                    note = ""
                }
                return IncomeLine(
                    id: a.key.uuidString,
                    name: a.name.isEmpty ? a.displayClassLabel : a.name,
                    kind: a.incomeKind == .none ? String(localized: "현금흐름") : a.incomeKind.label,
                    monthly: a.effectiveMonthlyIncome,
                    note: note
                )
            }
            .sorted { $0.monthly > $1.monthly }
        return lines
    }

    // 종류별 합계 — 칩으로 한눈에(배당 월 50만 · 월세 월 80만 …).
    private var incomeByKind: [(kind: String, monthly: Double)] {
        var dict: [String: Double] = [:]
        for line in incomeLines { dict[line.kind, default: 0] += line.monthly }
        return dict.map { (kind: $0.key, monthly: $0.value) }
            .sorted { $0.monthly > $1.monthly }
    }

    var body: some View {
        NavigationStack {
            Group {
                if assets.isEmpty {
                    VStack(spacing: 0) {
                        actionRow
                            .padding(.horizontal, Theme.gutter)
                            .padding(.top, 8)
                        emptyState
                    }
                } else {
                    catalogList
                }
            }
            .navigationDestination(isPresented: $showingSellSignals) { SellSignalsView().toolbar(.visible, for: .navigationBar) }
            .navigationDestination(isPresented: $showingFearGreed) { FearGreedView().toolbar(.visible, for: .navigationBar) }
            .background(Theme.bg.ignoresSafeArea())
            // 자산 탭에 들어올 때마다 최신화(15분 쓰로틀로 과도한 호출 방지).
            .task {
                seedOrderIfNeeded()
                await refresher.refreshIfStale(
                    assets: assets, settings: settings, context: context,
                    maxAge: RefreshManager.tabThrottle
                )
            }
            // Siri · Spotlight 에서 고른 자산을 연다.
            .onChange(of: AppRouter.shared.openAsset, initial: true) { _, key in
                guard let key else { return }
                editing = assets.first { $0.key == key }
                AppRouter.shared.openAsset = nil
            }
            // ⇧⌘N — 메뉴 막대에서 새 자산.
            .onChange(of: AppRouter.shared.addAssetRequested, initial: true) { _, asked in
                guard asked else { return }
                AppRouter.shared.addAssetRequested = false
                startNewAsset()
            }
            // 자산 변동 자동 기록은 RootView가 앱 전역에서 감지한다.
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingNew) {
                AssetEditor(asset: nil, nextSortOrder: assets.count,
                            initialClass: newClass, initialCustomLabel: newCustomLabel,
                            lockedClass: newLockedClass,
                            classTotal: newLockedClass ? newClassTotal : nil)
            }
            .confirmationDialog(
                pendingDelete.count == 1
                    ? "‘\(pendingDelete[0].name.isEmpty ? pendingDelete[0].displayClassLabel : pendingDelete[0].name)’을(를) 지울까요?"
                    : "자산 \(pendingDelete.count)개를 지울까요?",
                isPresented: Binding(get: { !pendingDelete.isEmpty },
                                     set: { if !$0 { pendingDelete = [] } }),
                titleVisibility: .visible
            ) {
                Button("자산 삭제", role: .destructive) { deletePending() }
                Button("취소", role: .cancel) { pendingDelete = [] }
            } message: {
                Text("매매 내역도 함께 지워져요. 지난 기록은 남습니다. 되돌릴 수 없어요.")
            }
            .sheet(item: $editing) { asset in
                AssetEditor(asset: asset, nextSortOrder: assets.count)
            }
            // 카테고리 먼저 고르는 흐름 — 고르면 닫히고, 그 카테고리 고정 에디터로.
            // (세부 종목을 저장해야 카테고리가 실제로 생긴다 = 빈 카테고리 없음)
            .sheet(isPresented: $showingCategoryPicker, onDismiss: {
                if let p = pendingCategory {
                    pendingCategory = nil
                    let subtotal = assets
                        .filter { $0.assetClass == p.cls && (p.cls != .custom || $0.customLabel == p.label) }
                        .reduce(0) { $0 + $1.netValue }
                    startNewAsset(p.cls, customLabel: p.label, lock: true, classTotal: subtotal)
                }
            }) {
                CategoryPickerSheet(assets: assets) { cls, label in
                    pendingCategory = (cls, label)
                    showingCategoryPicker = false
                }
            }
            .sheet(isPresented: $showingImport) {
                ScreenshotImportView(startingSortOrder: assets.count)
            }
            .sheet(isPresented: $showingBreakdown) { NetWorthBreakdownView() }
            .proPaywall($paywallFeature)
        }
    }

    private var catalogList: some View {
        List {
            Section {
                actionRow
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
            }
            // 1) 자산 구성 — 먼저.
            if !compositionEntries.isEmpty {
                Section {
                    compositionCard
                        .padding(.top, 8)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
            // 1.5) 매도 원칙 — 지금 눈여겨볼 종목이 있는지 한 줄로.
            if SellWatchCard.hasContent(assets) {
                Section {
                    SellWatchCard(showingAll: $showingSellSignals)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                // 팔 때 보는 원칙 옆에, 살 때 보는 시장 분위기.
                Section {
                    MarketMoodRow { showingFearGreed = true }
                        .padding(.vertical, 4)
                        .listRowBackground(Theme.surface)
                }
            }
            // 2) 내 자산 — 종류(카테고리)별로 묶어, 접고 펼치며 종목을 관리.
            ForEach(assetGroups) { group in
                Section {
                    if !collapsedGroups.contains(group.id) {
                        ForEach(group.assets) { asset in
                            Button { editing = asset } label: { row(asset) }
                                .listRowBackground(Theme.surface)
                        }
                        .onDelete { offsets in pendingDelete = offsets.map { group.assets[$0] } }
                        .onMove { from, to in move(in: group, from: from, to: to) }
                        Button {
                            startNewAsset(group.assetClass, customLabel: group.customLabel,
                                          lock: true, classTotal: group.subtotal)
                        } label: {
                            Label("\(group.title) 종목 추가", systemImage: "plus.circle")
                                .font(.subheadline)
                                .foregroundStyle(Theme.accentText)
                        }
                        .listRowBackground(Theme.surface)
                    }
                } header: {
                    groupHeader(group)
                }
                .textCase(nil)
            }
            // 2.5) 자산 도감 — 우표첩처럼 자산 종류를 수집하는 재미.
            Section {
                collectionCard
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            // 3) 그 다음 — 쓸 수 있는 돈/순자산 요약.
            Section {
                totalCard
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            // 3.5) 패시브 인컴 상세 — 월 현금흐름이 있을 때만.
            if monthlyIncome > 0 {
                Section {
                    passiveIncomeCard
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
            // 3.6) 패시브 인컴 만들기 — 방법 안내 + 놓친 수입원 원탭 추가.
            Section {
                passiveIncomeGuideCard
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            // 4) 팁 + 추가.
            Section {
                TipView(otherAssetsTip)
                    .tipBackground(Theme.surface)
                    .listRowBackground(Theme.surface)
                Button { startNewAsset() } label: {
                    Label("자산 추가", systemImage: "plus.circle")
                }
                .listRowBackground(Theme.surface)
            }
        }
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        // 제목 바가 없으니 목록 위 기본 여백을 줄여 버튼 줄을 다른 탭과 같은 높이에 둔다.
        .contentMargins(.top, 0, for: .scrollContent)
        #if !os(macOS)
        .environment(\.editMode, $editMode)
        #endif
    }

    // 제목 바 자리에 있던 버튼들 — 새로고침 · 편집 · 추가. 목록 첫 줄에서 함께 스크롤한다.
    private var actionRow: some View {
        HStack(spacing: 8) {
            Button { refreshNow() } label: {
                Group {
                    if refresher.isRefreshing {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .topActionChip()
            }
            .disabled(refresher.isRefreshing || assets.isEmpty)
            .accessibilityLabel("시세·배당 새로고침")
            Spacer()
            // 맥 목록은 편집 모드 없이 끌어 옮기고 지운다.
            #if !os(macOS)
            if !assets.isEmpty {
                Button {
                    withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                } label: {
                    Label(editMode.isEditing ? LocalizedStringKey("완료") : LocalizedStringKey("편집"),
                          systemImage: editMode.isEditing ? "checkmark" : "pencil")
                        .topActionChip()
                }
            }
            #endif
            Menu {
                if !assets.isEmpty {
                    Button { AppRouter.shared.showBalanceEntry = true } label: {
                        Label("잔액 입력", systemImage: "list.number")
                    }
                }
                Button { showingCategoryPicker = true } label: {
                    Label("카테고리 추가", systemImage: "folder.badge.plus")
                }
                Button { startNewAsset() } label: {
                    Label("직접 추가", systemImage: "square.and.pencil")
                }
                Button {
                    if pro.access.allows(ProFeature.screenshotImport.rawValue) {
                        showingImport = true
                    } else {
                        AppUsage.log(.paywallShown)
                        paywallFeature = .screenshotImport
                    }
                } label: {
                    Label("가져오기·맞추기",
                          systemImage: pro.access.allows(ProFeature.screenshotImport.rawValue)
                              ? "text.viewfinder" : "lock.fill")
                }
            } label: {
                Image(systemName: "plus").topActionChip()
            }
            .accessibilityLabel("자산 추가")
        }
        .buttonStyle(.plain)
    }

    private var totalCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("쓸 수 있는 돈 (유동)")
                .font(.caption)
                .foregroundStyle(Theme.textSecond)
            Text("\(Fmt.krw(liquidTotal))원")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(Theme.positive)
            Text("지금 바로 현금화해 쓸 수 있는 자산(현금·주식·코인 등)이에요. 실거주 부동산·전세보증금·연금처럼 묶인 돈과 부채는 빠집니다.")
                .font(.caption2)
                .foregroundStyle(Theme.textSecond)

            liquidityBar
            HStack(spacing: 10) {
                legendDot(String(localized: "유동 \(Fmt.krw(liquidTotal))원"), Theme.positive)
                if lockedTotal > 0 {
                    legendDot(String(localized: "묶임 \(Fmt.krw(lockedTotal))원"), Theme.textSecond.opacity(0.5))
                }
            }
            .font(.caption2)

            Button { showingBreakdown = true } label: {
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("순자산 \(Fmt.krw(total))원")
                            .font(.caption)
                        Text("\(Fmt.wonKo(total)) · 내역 보기")
                            .font(.caption2)
                    }
                    Image(systemName: "chevron.forward").font(.caption2)
                    Spacer()
                }
                .foregroundStyle(Theme.textSecond)
            }
            .buttonStyle(.plain)

            if monthlyIncome > 0 || totalDebtCost > 0 || totalGain != 0 {
                Divider().overlay(Theme.hairline)
                HStack(spacing: 0) {
                    if monthlyIncome > 0 {
                        flowStat(title: String(localized: "월 현금흐름"),
                                 value: String(localized: "+\(Fmt.krw(monthlyIncome))원"),
                                 tint: Theme.positive)
                    }
                    if totalDebtCost > 0 {
                        flowStat(title: String(localized: "부채가 가져가는 돈"),
                                 value: String(localized: "−\(Fmt.krw(totalDebtCost))원"),
                                 tint: Theme.negative)
                    }
                    if totalGain != 0 {
                        flowStat(title: String(localized: "총 평가 차익"),
                                 value: String(localized: "\(totalGain >= 0 ? "+" : "-")\(Fmt.krw(abs(totalGain)))원"),
                                 tint: totalGain >= 0 ? Theme.positive : Theme.negative)
                    }
                }
                if monthlyIncome > 0 {
                    Text("연 예상 배당·현금흐름 \(Fmt.krw(monthlyIncome * 12))원 (배당·이자·월세 등 합산)")
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecond)
                }
                if monthlyIncome > 0 && totalDebtCost > 0 {
                    let net = monthlyIncome - totalDebtCost
                    Text("월 순현금흐름 \(net >= 0 ? "+" : "−")\(Fmt.krw(abs(net)))원 (현금흐름 − 부채)")
                        .font(.caption2)
                        .foregroundStyle(net >= 0 ? Theme.positive : Theme.negative)
                }
            }
            refreshStatus
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    // 시세·배당 마지막 갱신 시각 + 탭하면 즉시 새로고침.
    @ViewBuilder private var refreshStatus: some View {
        Divider().overlay(Theme.hairline)
        Button { refreshNow() } label: {
            HStack(spacing: 6) {
                if refresher.isRefreshing {
                    ProgressView().controlSize(.mini)
                    Text(refresher.statusMessage ?? String(localized: "갱신 중…"))
                } else {
                    Image(systemName: "arrow.clockwise")
                    if let when = refresher.lastRefreshText {
                        Text("시세·배당 \(when) 갱신 · 탭하면 새로고침")
                    } else {
                        Text("시세·배당 새로고침")
                    }
                }
            }
            .font(.caption2)
            .foregroundStyle(Theme.textSecond)
        }
        .buttonStyle(.plain)
        .disabled(refresher.isRefreshing)
    }

    // 패시브 인컴 상세 — 월 현금흐름이 '어디서 얼마' 나오는지 펼쳐 보여준다.
    private var passiveIncomeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            AdaptiveRow {
                Text("패시브 인컴 상세")
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
            } trailing: {
                Text("월 +\(Fmt.krw(monthlyIncome))원")
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .foregroundStyle(Theme.positive)
            }
            Text("일하지 않아도 들어오는 돈이에요 — 어떤 자산이 어떤 방식으로 얼마씩 만드는지.")
                .font(.caption2)
                .foregroundStyle(Theme.textSecond)

            // 종류별 합계 칩.
            if incomeByKind.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(incomeByKind, id: \.kind) { g in
                            Text("\(g.kind) 월 \(Fmt.krw(g.monthly))원")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Theme.surfaceHigh)
                                .foregroundStyle(Theme.textPrimary)
                                .clipShape(Capsule())
                        }
                    }
                }
            }

            Divider().overlay(Theme.hairline)

            // 자산별 — 큰 금액부터. 긴 ETF 이름이 좁은 칸에서 여러 줄로 쪼개지지 않게
            // 이름은 카드 폭 전체를 쓰고, 그 아래 한 줄에 방식과 월 금액을 둔다.
            // (연 금액은 맨 아래 '연 합계' 가 대신한다.)
            ForEach(incomeLines) { line in
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    AdaptiveRow {
                        Text(line.note.isEmpty ? line.kind : "\(line.kind) · \(line.note)")
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecond)
                    } trailing: {
                        Text("월 \(Fmt.krw(line.monthly))원")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(Theme.positive)
                    }
                }
            }

            Text("연 합계 \(Fmt.krw(monthlyIncome * 12))원 (배당·이자·월세·연금·스테이킹 등)")
                .font(.caption2)
                .foregroundStyle(Theme.textSecond)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    // 패시브 인컴을 만드는 대표 경로 — 누르면 그 종류의 자산을 바로 추가.
    private struct IncomeRoute { let title: String; let cls: AssetClass; let desc: String }
    private var incomeRoutes: [IncomeRoute] {
        [
            .init(title: String(localized: "배당주"), cls: .stocks, desc: String(localized: "주식 배당금 · 코스피 ~2%, S&P500 ~1.5%")),
            .init(title: String(localized: "고배당 ETF·펀드"), cls: .fund, desc: String(localized: "고배당 ETF ~4.5% · 자동 분산")),
            .init(title: String(localized: "월세 부동산"), cls: .realEstate, desc: String(localized: "오피스텔 ~5%, 아파트 ~2.4%")),
            .init(title: String(localized: "예금·적금 이자"), cls: .cash, desc: String(localized: "예금 ~3% · 가장 안전")),
            .init(title: String(localized: "채권 이자"), cls: .bond, desc: String(localized: "국채·회사채 표면이자")),
            .init(title: String(localized: "연금"), cls: .pension, desc: String(localized: "연금저축·IRP 운용수익 ~3~5%")),
            .init(title: String(localized: "코인 스테이킹"), cls: .crypto, desc: String(localized: "ETH 스테이킹 ~3~4%")),
        ]
    }

    // "패시브 인컴 만들기" — 방법별 설명 + 원탭 추가. 놓친 수입원을 한눈에.
    private var passiveIncomeGuideCard: some View {
        let owned = collectedClasses
        return VStack(alignment: .leading, spacing: 12) {
            Text("패시브 인컴 만들기")
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            Text("일하지 않아도 돈이 들어오게 하는 대표적인 방법이에요. 누르면 바로 그 자산을 추가할 수 있어요.")
                .font(.caption2)
                .foregroundStyle(Theme.textSecond)
            ForEach(incomeRoutes, id: \.title) { route in
                Button { startNewAsset(route.cls, lock: true) } label: {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(Color(hexCode: route.cls.colorHex))
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(route.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                if owned.contains(route.cls) {
                                    Text("보유 중")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Theme.positive.opacity(0.18))
                                        .foregroundStyle(Theme.positive)
                                        .clipShape(Capsule())
                                }
                            }
                            Text(route.desc)
                                .font(.caption2)
                                .foregroundStyle(Theme.textSecond)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Theme.accentText)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func flowStat(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(Theme.textSecond)
            Text(value)
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func legendDot(_ label: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).foregroundStyle(Theme.textSecond)
        }
    }

    // Split bar: spendable (유동) vs locked (묶임).
    private var liquidityBar: some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                if liquidTotal > 0 {
                    Theme.positive
                        .frame(width: max(2, geo.size.width * (total > 0 ? liquidTotal / total : 0)))
                }
                if lockedTotal > 0 {
                    Theme.textSecond.opacity(0.4)
                        .frame(width: max(2, geo.size.width * (total > 0 ? lockedTotal / total : 0)))
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 8)
    }

    // Positive net value per asset class, for the composition chart.
    // 비율(금액)이 큰 종류부터 — 도넛·범례가 큰 순서로 보이게 정렬.
    private var compositionEntries: [(assetClass: AssetClass, amount: Double)] {
        AssetClass.allCases.compactMap { ac -> (assetClass: AssetClass, amount: Double)? in
            guard ac != .debt else { return nil }
            let sum = assets.filter { $0.assetClass == ac }
                .reduce(0) { $0 + max(0, $1.netValue) }
            return sum > 0 ? (ac, sum) : nil
        }
        .sorted { $0.amount > $1.amount }
    }
    // Debt magnitude, gross assets, and the toggle's effective mode — mirror the
    // dashboard so 총자산/순자산 behaves the same on both screens.
    private var debtTotal: Double { abs(assets.filter { $0.isDebt }.reduce(0) { $0 + $1.netValue }) }
    private var grossAssets: Double { compositionEntries.reduce(0) { $0 + $1.amount } }
    private var hasDebt: Bool { debtTotal > 0 }
    // 부채 비율 = 부채 ÷ 보유 자산. 자산 대비 빚이 얼마나 되는지.
    private var debtRatio: Double { grossAssets > 0 ? debtTotal / grossAssets : 0 }
    private var effectiveMode: AssetTotalMode { hasDebt ? totalMode : .gross }
    // Chart/legend rows: assets always; 순자산 mode adds a debt slice.
    private var compositionRows: [(assetClass: AssetClass, amount: Double)] {
        var rows = compositionEntries
        if effectiveMode == .net && debtTotal > 0 {
            rows.append((assetClass: .debt, amount: debtTotal))
        }
        return rows
    }

    // 탭으로 선택된 도넛 조각 → 해당 카테고리. selectedSlice(누적 각도값)를 행 누적합과 대조.
    private var selectedCompRow: (assetClass: AssetClass, amount: Double)? {
        guard let sel = selectedSlice else { return nil }
        var cum = 0.0
        for r in compositionRows {
            if sel >= cum && sel < cum + r.amount { return r }
            cum += r.amount
        }
        return nil
    }
    // 범례 탭 시 그 카테고리 조각의 중앙 각도값 — 도넛 선택과 연동.
    private func sliceMidAngle(for ac: AssetClass) -> Double? {
        var cum = 0.0
        for r in compositionRows {
            if r.assetClass == ac { return cum + r.amount / 2 }
            cum += r.amount
        }
        return nil
    }

    private var compositionTitle: some View {
        Text("자산 구성")
            .font(.headline)
            .foregroundStyle(Theme.textPrimary)
    }

    private var totalModePicker: some View {
        Picker("", selection: $totalMode) {
            ForEach(AssetTotalMode.allCases) { mode in
                Text(LocalizedStringKey(mode.rawValue)).tag(mode)
            }
        }
        .pickerStyle(.segmented)
    }

    private var assetCountLabel: some View {
        Text("\(assets.count)개 자산")
            .font(.caption)
            .foregroundStyle(Theme.textSecond)
    }

    // Donut chart + legend showing how net worth breaks down by class.
    private var compositionCard: some View {
        let rows = compositionRows
        let sum = rows.reduce(0) { $0 + $1.amount }
        return VStack(alignment: .leading, spacing: 16) {
            // 말이 긴 언어(그리스어 등)에선 제목 옆에 안 들어가므로 아래 줄로 내린다.
            ViewThatFits(in: .horizontal) {
                HStack {
                    compositionTitle
                    Spacer()
                    if hasDebt { totalModePicker.fixedSize() } else { assetCountLabel }
                }
                VStack(alignment: .leading, spacing: 10) {
                    compositionTitle
                    if hasDebt { totalModePicker } else { assetCountLabel }
                }
            }

            if hasDebt {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Fmt.krw(effectiveMode == .gross ? grossAssets : total))원")
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .foregroundStyle(effectiveMode == .gross ? Theme.textPrimary : Theme.accentText)

                    // 부채 비율 — 자산 대비 빚의 크기를 한 줄 바로.
                    HStack(spacing: 8) {
                        Text("부채 비율")
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecond)
                            .fixedSize()
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.hairline)
                                Capsule().fill(Theme.negative.opacity(0.8))
                                    .frame(width: max(2, geo.size.width * min(debtRatio, 1)))
                            }
                        }
                        .frame(height: 6)
                        Text(Fmt.percent(debtRatio, fraction: 1))
                            .font(.system(.caption2, design: .rounded).weight(.semibold))
                            .foregroundStyle(Theme.negative)
                            .fixedSize()
                    }
                    .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            let selSlice = selectedCompRow
            Chart(rows, id: \.assetClass) { item in
                SectorMark(
                    angle: .value("금액", item.amount),
                    innerRadius: .ratio(0.62),
                    angularInset: 2
                )
                .foregroundStyle(Color(hexCode: item.assetClass.colorHex))
                .cornerRadius(4)
                .opacity(selSlice == nil || selSlice?.assetClass == item.assetClass ? 1 : 0.3)
                .accessibilityLabel(item.assetClass.label)
                .accessibilityValue("\(Fmt.krw(item.amount))원")
            }
            .dataAxisLeftToRight()
            .chartAngleSelection(value: $selectedSlice)
            // 중앙 라벨은 차트 위(overlay)에 — 배경에 두면 긴 금액이 도넛 링에
            // 가려진다. 구멍 폭 안에서만 그리고 길면 자동 축소해 항상 보이게.
            .chartOverlay { _ in
                GeometryReader { geo in
                    // 도넛 구멍 지름 ≈ 차트 짧은 변 × innerRadius(0.62), 여유 8pt.
                    let hole = min(geo.size.width, geo.size.height) * 0.62 - 8
                    VStack(spacing: 2) {
                        Text(selSlice?.assetClass.label ?? String(localized: "전체"))
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecond)
                        Text("\(Fmt.krw(selSlice?.amount ?? sum))원")
                            .font(.system(.subheadline, design: .rounded).weight(.bold))
                            .foregroundStyle(selSlice.map { Color(hexCode: $0.assetClass.colorHex) } ?? Theme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        if let selSlice, sum > 0 {
                            Text(Fmt.percent(selSlice.amount / sum, fraction: 0))
                                .font(.caption2)
                                .foregroundStyle(Theme.textSecond)
                        }
                    }
                    .frame(maxWidth: hole)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .allowsHitTesting(false)   // 도넛 조각 탭 선택은 그대로 동작.
                }
            }
            .frame(height: 170)
            .animation(.easeInOut(duration: 0.3), value: selectedSlice)
            .animation(.easeInOut(duration: 0.45), value: rows.map(\.amount))

            // 범례는 줄마다 모양이 같아야 읽힌다 — 모든 줄이 한 줄에 들어가면 한 줄로,
            // 하나라도 넘치면(긴 언어) 모든 줄을 '이름 / 금액·비율' 두 줄로 같이 바꾼다.
            ViewThatFits(in: .horizontal) {
                legendList(rows, sum: sum, selSlice: selSlice, stacked: false)
                legendList(rows, sum: sum, selSlice: selSlice, stacked: true)
            }
            .animation(.easeInOut(duration: 0.3), value: selectedSlice)
            .animation(.easeInOut(duration: 0.45), value: rows.map(\.assetClass))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func legendList(_ rows: [(assetClass: AssetClass, amount: Double)], sum: Double,
                            selSlice: (assetClass: AssetClass, amount: Double)?, stacked: Bool) -> some View {
        VStack(spacing: 4) {
            ForEach(rows, id: \.assetClass) { item in
                let isDebt = item.assetClass == .debt
                let selected = selSlice?.assetClass == item.assetClass
                let name = HStack(spacing: 10) {
                    Circle()
                        .fill(Color(hexCode: item.assetClass.colorHex))
                        .frame(width: 10, height: 10)
                    Text(item.assetClass.label)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: !stacked, vertical: true)
                }
                let figures = HStack(spacing: 10) {
                    Text("\(isDebt ? "-" : "")\(Fmt.krw(item.amount))원")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(isDebt ? Theme.negative : Theme.textSecond)
                    if stacked { Spacer(minLength: 4) }
                    Text(Fmt.percent(sum > 0 ? item.amount / sum : 0, fraction: 0))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.textSecond)
                        .frame(minWidth: 36, alignment: .trailing)
                }
                .fixedSize(horizontal: !stacked, vertical: false)
                Group {
                    if stacked {
                        VStack(alignment: .leading, spacing: 2) {
                            name
                            figures.padding(.leading, 20)
                        }
                    } else {
                        HStack(spacing: 10) {
                            name
                            Spacer(minLength: 8)
                            figures
                        }
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 8)
                .background(selected ? Color(hexCode: item.assetClass.colorHex).opacity(0.14) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        // 범례를 탭해도 선택/해제 — 도넛과 연동.
                        selectedSlice = selected ? nil : sliceMidAngle(for: item.assetClass)
                    }
                }
            }
        }
    }

    // 도감 대상 종류 — 직접 입력·부채는 수집 개념에서 제외.
    private var collectibleClasses: [AssetClass] {
        AssetClass.allCases.filter { $0 != .custom && $0 != .debt }
    }
    private var collectedClasses: Set<AssetClass> {
        Set(assets.map(\.assetClass))
    }

    // 자산 도감 — 보유한 종류는 색으로 채워지고, 미보유 칸을 누르면 바로 그
    // 종류의 자산 추가로 이어진다.
    private var collectionCard: some View {
        let collected = collectedClasses
        let total = collectibleClasses.count
        let count = collectibleClasses.filter { collected.contains($0) }.count
        return VStack(alignment: .leading, spacing: 14) {
            AdaptiveRow {
                Text("자산 도감")
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
            } trailing: {
                Text("\(count)/\(total) 수집")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(count == total ? Theme.accentText : Theme.textSecond)
                    .contentTransition(.numericText(value: Double(count)))
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
                ForEach(collectibleClasses) { ac in
                    let owned = collected.contains(ac)
                    Button { if !owned { startNewAsset(ac, lock: true) } } label: {
                        VStack(spacing: 5) {
                            Image(systemName: owned ? ac.symbolName : "plus")
                                .font(.subheadline)
                                .foregroundStyle(owned ? Color(hexCode: ac.colorHex) : Theme.textSecond.opacity(0.5))
                                .frame(height: 18)
                            Text(ac.label)
                                .font(.caption2)
                                .foregroundStyle(owned ? Theme.textPrimary : Theme.textSecond.opacity(0.6))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(owned ? Color(hexCode: ac.colorHex).opacity(0.13) : Theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(owned ? Color(hexCode: ac.colorHex).opacity(0.45) : Theme.hairline,
                                        style: owned ? StrokeStyle(lineWidth: 1)
                                                     : StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(owned)
                    .accessibilityLabel("추가")
                    // 도장 찍기 — 칸이 채워지는 순간 크게 나타나 쾅 눌리듯 안착.
                    // owned가 바뀌면 id가 바뀌어 새 뷰로 취급 → 삽입 트랜지션 실행.
                    .id("\(ac.rawValue)-\(owned)")
                    .transition(.asymmetric(
                        insertion: .scale(scale: 1.6).combined(with: .opacity),
                        removal: .identity))
                }
            }
            Text(count == total
                 ? "모든 자산 종류를 수집했어요! 🎉"
                 : "빈 칸을 누르면 그 종류의 자산을 바로 추가할 수 있어요.")
                .font(.caption2)
                .foregroundStyle(Theme.textSecond)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // 저장 직후(시트 닫히며 목록 갱신) 찍히자마자 스프링으로 움직이게.
        .animation(.spring(duration: 0.55, bounce: 0.45), value: collected)
        .tapFeedback(.success, trigger: count) { old, new in new > old }
        .cardStyle()
    }

    // 종류 색 점·종류 이름은 섹션 머리가 이미 말해 주므로 줄에는 두지 않는다.
    private func row(_ asset: Asset) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(asset.name.isEmpty ? asset.displayClassLabel : asset.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                // 종류·표시 … 월 수입/비용 — 한 줄에 안 들어가면 수입/비용을 다음 줄로.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { rowTags(asset); rowFlows(asset) }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) { rowTags(asset) }
                        HStack(spacing: 6) { rowFlows(asset) }
                    }
                }
                .font(.caption2)
                // 보유 수량 한 줄 — 예) 32주 · 평단 387,500원. 목록에서 바로 몇 주인지 보이게.
                if asset.quantity > 0,
                   asset.assetClass == .stocks || asset.assetClass == .fund || asset.assetClass == .crypto {
                    let unit = asset.assetClass == .crypto ? String(localized: "개") : String(localized: "shares.unit", defaultValue: "주")
                    let avg = asset.averagePrice
                    Text(avg > 0
                         ? "\(Fmt.number(asset.quantity))\(unit) · 평단 \(Fmt.krw(avg))원"
                         : "\(Fmt.number(asset.quantity))\(unit)")
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecond)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // 세부 종목 한 줄 요약 — 예) 삼성전자 1,000만 · 애플 2,000만
                if !asset.detailList.isEmpty {
                    Text(asset.sortedDetails.map { "\($0.name) \(Fmt.krw($0.amount))" }
                        .joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecond)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // 전세 보증금 구성 — 오른쪽 금액 열에 붙이면 이름·부제목이
                // 다 잘리므로, 왼쪽 전체 폭에서 축약 표기(억/만)로 보여준다.
                if asset.depositReceived > 0 {
                    Text("현금 \(Fmt.wonKo(asset.depositCash)) + 지분 \(Fmt.wonKo(asset.equityValue))")
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecond)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // 오른쪽엔 합계 한 줄만 — 억 단위 금액도 이름을 누르지 않게,
            // 넘치면 살짝 줄여서 한 줄에 맞춘다.
            Text("\(Fmt.krw(asset.netValue))원")
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(asset.netValue < 0 ? Theme.negative : Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .layoutPriority(1)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private func rowTags(_ asset: Asset) -> some View {
        // 부동산은 거주·임대 같은 쓰임이 종류와 다른 정보라 남긴다.
        if asset.assetClass == .realEstate {
            Text(asset.realEstateUse.label)
                .foregroundStyle(Color(hexCode: asset.assetClass.colorHex))
                .fixedSize()
        }
        if asset.liquidity == .locked {
            Image(systemName: "lock.fill")
                .foregroundStyle(Theme.textSecond)
        }
        if asset.autoPriced {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .foregroundStyle(Theme.accentText)
        }
        // 매도 원칙에 닿았거나 가까우면 목록에서도 바로 보이게.
        if let st = SellWatch.status(asset), st.signal != .holding {
            SellSignalChip(status: st)
        }
        if let rs = SellWatch.reentryStatus(asset), rs.buyNow != nil {
            ReentryChip(status: rs)
        }
    }

    @ViewBuilder private func rowFlows(_ asset: Asset) -> some View {
        if asset.effectiveMonthlyIncome > 0 {
            Text("월 \(Fmt.wonKo(asset.effectiveMonthlyIncome))")
                .foregroundStyle(Theme.positive)
                .fixedSize()
        }
        if asset.monthlyDebtCost > 0 {
            Text("월 −\(Fmt.wonKo(asset.monthlyDebtCost))")
                .foregroundStyle(Theme.negative)
                .fixedSize()
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "tray.full")
                .font(.system(.largeTitle))
                .foregroundStyle(Theme.textSecond)
            Text("내 자산을 먼저 등록해보세요.")
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            Text("주식·코인·부동산·전세·현금 등\n보유한 자산을 목록으로 만들어 추적합니다.")
                .multilineTextAlignment(.center)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecond)
            Button { startNewAsset() } label: {
                Text("자산 추가")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Theme.accent)
                    .foregroundStyle(Color.black)
                    .clipShape(Capsule())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
        .background(Theme.bg)
    }

    private func deletePending() {
        for a in pendingDelete { context.delete(a) }
        pendingDelete = []
        context.saveReporting(String(localized: "삭제"))
    }

    // Open the editor for a brand-new holding, pre-set to a category so the
    // user only fills in the name + amount. `lock`이면 종류 변경 불가(그룹의
    // '종목 추가') — 그 종류 합계를 컨텍스트로 함께 넘긴다.
    private func startNewAsset(_ cls: AssetClass = .stocks, customLabel: String = "",
                               lock: Bool = false, classTotal: Double = 0) {
        newClass = cls
        newCustomLabel = customLabel
        newLockedClass = lock
        newClassTotal = classTotal
        showingNew = true
    }

    private func toggleGroup(_ id: String) {
        if collapsedGroups.contains(id) { collapsedGroups.remove(id) }
        else { collapsedGroups.insert(id) }
    }

    // 카탈로그를 종류별 그룹으로 — 값이 크게 출렁이는 종류(코인 · 주식)부터, 현금 · 부채는 아래.
    // 그룹 안은 사용자가 편집에서 끌어 정한 순서(sortOrder). 직접 입력은 라벨별로 갈라 따로 묶는다.
    private var assetGroups: [AssetGroup] {
        var groups: [AssetGroup] = []
        for ac in AssetClass.byVolatility {
            let members = assets.filter { $0.assetClass == ac }   // @Query 가 sortOrder 순
            guard !members.isEmpty else { continue }
            if ac == .custom {
                var labels: [String] = []
                for m in members where !labels.contains(m.customLabel) { labels.append(m.customLabel) }
                for label in labels {
                    groups.append(AssetGroup(id: "custom:\(label)",
                                             assetClass: ac,
                                             title: label.isEmpty ? ac.label : label,
                                             customLabel: label,
                                             assets: members.filter { $0.customLabel == label }))
                }
            } else {
                groups.append(AssetGroup(id: ac.rawValue, assetClass: ac, title: ac.label,
                                         customLabel: "", assets: members))
            }
        }
        return groups
    }

    /// 편집에서 끌어 옮긴 순서를 저장한다 — 화면에 보이는 순서대로 전체 번호를 다시 매긴다.
    private func move(in group: AssetGroup, from: IndexSet, to: Int) {
        var moved = group.assets
        moved.move(fromOffsets: from, toOffset: to)
        let ordered = assetGroups.flatMap { $0.id == group.id ? moved : $0.assets }
        for (i, a) in ordered.enumerated() where a.sortOrder != i { a.sortOrder = i }
        context.saveReporting(String(localized: "자산"))
    }

    /// 처음 한 번, 그룹 안 순서를 그동안 보이던 대로(금액 큰 순) 번호로 굳혀 둔다.
    private func seedOrderIfNeeded() {
        guard !orderSeeded, !assets.isEmpty else { return }
        let ordered = assetGroups.flatMap { g in g.assets.sorted { abs($0.netValue) > abs($1.netValue) } }
        for (i, a) in ordered.enumerated() where a.sortOrder != i { a.sortOrder = i }
        context.saveReporting(String(localized: "자산"))
        orderSeeded = true
    }

    // Tappable category header: chevron + icon + name + count, and the group's
    // net subtotal on the right (red & negative for the debt group).
    private func groupHeader(_ group: AssetGroup) -> some View {
        let collapsed = collapsedGroups.contains(group.id)
        let subtotal = group.subtotal
        return Button { toggleGroup(group.id) } label: {
            HStack(spacing: 8) {
                Image(systemName: collapsed ? "chevron.forward" : "chevron.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.textSecond)
                    .frame(width: 10)
                Circle()
                    .fill(Color(hexCode: group.assetClass.colorHex))
                    .frame(width: 8, height: 8)
                Text(group.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("\(group.assets.count)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.textSecond)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Theme.surfaceHigh)
                    .clipShape(Capsule())
                Spacer()
                Text("\(subtotal < 0 ? "−" : "")\(Fmt.krw(abs(subtotal)))원")
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(subtotal < 0 ? Theme.negative : Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(collapsed ? String(localized: "접힘") : String(localized: "펼침"))
    }
}

// One category section in the catalog: a group of holdings sharing an asset
// class (custom holdings split further by their user-typed label).
extension AssetClass {
    /// 자산 탭 묶음 순서 — 값이 크게 출렁이는 종류부터. 부채는 맨 아래.
    static let byVolatility: [AssetClass] = [
        .crypto, .stocks, .fund, .valuables, .realEstate, .pension, .bond, .vehicle,
        .ip, .custom, .other, .insurance, .receivable, .jeonse, .deposit, .cash, .debt,
    ]
}

struct AssetGroup: Identifiable {
    let id: String
    let assetClass: AssetClass
    let title: String
    let customLabel: String
    let assets: [Asset]
    // Net contribution of the group (debts subtract).
    var subtotal: Double { assets.reduce(0) { $0 + $1.netValue } }
}

// 카테고리(자산 종류)를 먼저 고르는 시트. 고르면 그 카테고리가 고정된 종목
// 입력으로 이어진다. 이미 자산이 있는 카테고리는 현재 합계를 함께 표시.
struct CategoryPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let assets: [Asset]
    let onPick: (AssetClass, String) -> Void

    @State private var customLabel = ""

    private func subtotal(for ac: AssetClass) -> Double {
        assets.filter { $0.assetClass == ac }.reduce(0) { $0 + $1.netValue }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(AssetClass.allCases.filter { $0 != .custom }) { ac in
                        Button { onPick(ac, "") } label: {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(Color(hexCode: ac.colorHex))
                                    .frame(width: 8, height: 8)
                                Text(ac.label)
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer()
                                let t = subtotal(for: ac)
                                if t != 0 {
                                    Text("\(t < 0 ? "−" : "")\(Fmt.krw(abs(t)))원")
                                        .font(.system(.subheadline, design: .rounded))
                                        .foregroundStyle(t < 0 ? Theme.negative : Theme.textSecond)
                                }
                            }
                        }
                    }
                } header: {
                    Text("카테고리 선택")
                } footer: {
                    Text("고르면 바로 그 카테고리의 종목 입력으로 이어져요. 종목을 저장하면 목록에 카테고리가 생깁니다.")
                        .font(.caption)
                }

                Section("직접 입력") {
                    HStack(spacing: 6) {
                        TextField("카테고리 이름 (예: 회원권, 사업 지분)", text: $customLabel)
                        Button {
                            onPick(.custom, customLabel.trimmingCharacters(in: .whitespaces))
                        } label: {
                            Image(systemName: "arrow.forward.circle.fill")
                                .foregroundStyle(customLabel.trimmingCharacters(in: .whitespaces).isEmpty
                                                 ? Theme.textSecond.opacity(0.4) : Theme.accent)
                        }
                        .buttonStyle(.borderless)
                        .disabled(customLabel.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityLabel("추가")
                    }
                }
            }
            .navigationTitle("카테고리 추가")
            .navigationBarTitleDisplayMode(.inline)
            .scrollIndicators(.hidden)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소", systemImage: "xmark") { dismiss() } }
            }
        }
    }
}

// Detailed editor for a single holding: define it, enter its scale (manually
// or via live quote), and see how its value has tracked over past records.
struct AssetEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var settingsList: [FireSettings]
    @Query(sort: \NetWorthSnapshot.date) private var snapshots: [NetWorthSnapshot]
    @Query(sort: \Asset.sortOrder) private var allAssets: [Asset]
    @EnvironmentObject private var pro: LeeoStore
    @State private var paywallFeature: ProFeature?

    let asset: Asset?
    let nextSortOrder: Int
    @AppStorage(DemoData.activeKey) private var demoActive = false
    @State private var confirmingDelete = false
    // 그룹의 '종목 추가'로 열렸을 때 — 종류를 고정하고 세부 정보만 입력받는다.
    let lockedClass: Bool
    // 고정된 종류의 현재 합계(그룹 소계) — 컨텍스트로 보여줌.
    let classTotal: Double?

    @State private var name = ""
    @State private var assetClass: AssetClass = .stocks
    @State private var customLabel = ""
    @State private var amount = ""
    @State private var symbol = ""
    @State private var quantity = ""
    @State private var currency = "KRW"
    @State private var auto = false
    @State private var unitPriceKRW: Double = 0
    @State private var lastPriced: Date?
    @State private var fetching = false
    @State private var status = ""
    @State private var failed = false
    // 티커·종목코드 칸 포커스 — 칸을 떠나면 API로 이름을 자동 조회한다.
    @FocusState private var tickerFocused: Bool
    @State private var lookingUpName = false

    // Cash flow / yield
    @State private var incomeKind: IncomeKind = .none
    @State private var monthlyIncome = ""
    @State private var annualYieldPct = ""
    @State private var depositReceived = ""
    @State private var depositLiquid = true
    @State private var costBasis = ""
    @State private var realEstateUse: RealEstateUse = .residence

    // Liquidity
    @State private var liquidity: Liquidity = .liquid

    // 새 자산은 간단 입력(종류·이름·금액)으로 시작 — 세부 설정은 펼쳐서.
    // 기존 자산 편집은 저장된 값이 보이도록 전체 폼.
    @State private var showAdvanced: Bool

    // 세부 종목 드래프트 — 저장 시점에 Asset.details로 동기화.
    private struct DetailDraft: Identifiable {
        let id = UUID()
        var name: String
        var amount: String
    }
    @State private var detailDrafts: [DetailDraft] = []
    @State private var newDetailName = ""
    @State private var newDetailAmount = ""

    // 매매 원장 드래프트 — 저장 시점에 Asset.trades로 동기화한다.
    // 원장이 비어 있지 않으면 보유 수량·투자 원금은 여기서 계산한 값이 진실.
    @State private var tradeRows: [TradeRow] = []
    @State private var showTradeForm = false
    @State private var tradeKind: TradeKind = .buy
    @State private var tradeDate = Date()
    @State private var tradeQty = ""
    @State private var tradePrice = ""
    @State private var tradeAmountText = ""
    // 수정 중인 거래 — 비어 있으면 새 거래를 추가하는 중.
    @State private var editingTradeID: UUID?
    // 매도 원칙 — 목표 매도가(1주·개당, 원)와 고점 대비 하락 알림(%).
    @State private var sellTarget = ""
    @State private var stopPct: Double = 10
    // 다시 사는 원칙 — 판 뒤 저점에서 오르면(%) 3분의 1, 그 뒤 간격(%)마다 3분의 1씩.
    @State private var reentryPct: Double = 10
    @State private var reentryStepPct: Double = 5

    // Seed all editor state directly from the asset so that opening the editor
    // does not mutate `assetClass` (which would trigger onChange and clobber the
    // stored liquidity/income with class-suggested defaults).
    init(asset: Asset?, nextSortOrder: Int,
         initialClass: AssetClass = .stocks, initialCustomLabel: String = "",
         lockedClass: Bool = false, classTotal: Double? = nil) {
        self.asset = asset
        self.nextSortOrder = nextSortOrder
        self.lockedClass = lockedClass
        self.classTotal = classTotal
        _showAdvanced = State(initialValue: asset != nil)
        let cls = asset?.assetClass ?? initialClass
        _name = State(initialValue: asset?.name ?? "")
        _assetClass = State(initialValue: cls)
        _customLabel = State(initialValue: asset?.customLabel ?? initialCustomLabel)
        _amount = State(initialValue: asset.map { $0.amount > 0 ? String(Int($0.amount)) : "" } ?? "")
        _symbol = State(initialValue: asset?.symbol ?? "")
        _quantity = State(initialValue: asset.map { $0.quantity > 0 ? Fmt.trimNumber($0.quantity) : "" } ?? "")
        _tradeRows = State(initialValue: asset?.recentTrades.map(TradeRow.init) ?? [])
        _currency = State(initialValue: asset?.currency ?? "KRW")
        _auto = State(initialValue: asset?.autoPriced ?? false)
        _unitPriceKRW = State(initialValue: asset?.unitPriceKRW ?? 0)
        _lastPriced = State(initialValue: asset?.lastPriced)
        _incomeKind = State(initialValue: asset?.incomeKind ?? IncomeKind.suggested(for: cls))
        _monthlyIncome = State(initialValue: asset.map { $0.monthlyIncome > 0 ? String(Int($0.monthlyIncome)) : "" } ?? "")
        _annualYieldPct = State(initialValue: asset.map { $0.annualYieldPct > 0 ? Fmt.trimNumber($0.annualYieldPct) : "" } ?? "")
        _depositReceived = State(initialValue: asset.map { $0.depositReceived > 0 ? String(Int($0.depositReceived)) : "" } ?? "")
        _depositLiquid = State(initialValue: asset?.depositLiquid ?? true)
        _costBasis = State(initialValue: asset.map { $0.costBasis > 0 ? String(Int($0.costBasis)) : "" } ?? "")
        _realEstateUse = State(initialValue: asset?.realEstateUse ?? .residence)
        _liquidity = State(initialValue: asset?.liquidity ?? Liquidity.suggested(for: cls))
        _sellTarget = State(initialValue: asset.map { $0.sellTargetPrice > 0 ? String(Int($0.sellTargetPrice)) : "" } ?? "")
        _stopPct = State(initialValue: asset?.trailingStopPct ?? 10)
        _reentryPct = State(initialValue: asset?.reentryPct ?? 10)
        _reentryStepPct = State(initialValue: asset?.reentryStepPct ?? 5)
        _detailDrafts = State(initialValue: (asset?.sortedDetails ?? []).map {
            DetailDraft(name: $0.name, amount: $0.amount > 0 ? String(Int($0.amount)) : "")
        })
    }

    private var settings: FireSettings { settingsList.first ?? FireSettings() }

    // This holding's value at each past record, stitched by catalog key.
    private var history: [(date: Date, amount: Double)] {
        guard let key = asset?.key else { return [] }
        return snapshots.compactMap { snap -> (Date, Double)? in
            guard let entry = snap.entryList.first(where: { $0.catalogKey == key }) else { return nil }
            return (snap.date, entry.amount)
        }
        .sorted { $0.0 < $1.0 }
        .map { (date: $0.0, amount: $0.1) }
    }

    var body: some View {
        NavigationStack {
            Form {
                // 데모를 보는 중엔 여기 넣은 게 데모와 함께 사라진다 — 넣기 전에 알린다.
                if demoActive {
                    Section {
                        Label("지금은 데모 데이터를 보는 중이에요. 여기서 추가·수정한 내용은 데모를 끄면 사라져요. 내 자산은 맨 위 배너에서 데모를 끈 뒤 넣어 주세요.",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(Theme.negative)
                    }
                }
                // 주식·코인·부동산은 티커·종목코드를 가장 먼저 입력 — 입력하면 이름이
                // 자동으로 채워지고 시세 자동도 켜진다. (그 외 종류는 아무것도 안 보임)
                tickerSection

                Section("기본 정보") {
                    if lockedClass {
                        // 그룹에서 들어옴 — 종류는 고정, 현재 그룹 합계를 컨텍스트로.
                        HStack {
                            Text(lockedTitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color(hexCode: assetClass.colorHex))
                            Spacer()
                            if let t = classTotal, t != 0 {
                                Text("현재 \(Fmt.krw(t))원")
                                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                    .foregroundStyle(Theme.textPrimary)
                            }
                        }
                    } else {
                        Picker("종류", selection: $assetClass) {
                            ForEach(AssetClass.allCases) { ac in Text(ac.label).tag(ac) }
                        }
                        .onChange(of: assetClass) { _, newValue in
                            if !newValue.supportsAutoPrice { auto = false }
                            liquidity = Liquidity.suggested(for: newValue)
                            // 종류가 바뀌면 그 종류에 맞는 소득 유형으로 정렬.
                            let kinds = newValue == .realEstate ? [IncomeKind.rent] : newValue.incomeKinds
                            if !kinds.contains(incomeKind) {
                                incomeKind = kinds.contains(IncomeKind.suggested(for: newValue))
                                    ? IncomeKind.suggested(for: newValue)
                                    : (kinds.first ?? .none)
                            }
                        }
                        if assetClass == .custom {
                            TextField("종류 직접 입력 (예: 회원권, 한정판, 사업 지분)", text: $customLabel)
                        }
                    }
                    TextField(namePlaceholder, text: $name)
                }

                // 세부 종목 — 평가액을 종목별로 쪼개 할당 (부채 제외).
                // 눈에 잘 띄도록 기본 정보 바로 다음, 최상단에 노출.
                if showAdvanced && !isDebt {
                    detailSection
                }

                if showAdvanced && assetClass == .realEstate {
                    Section {
                        Picker("이용 형태", selection: $realEstateUse) {
                            ForEach(RealEstateUse.allCases) { use in
                                Label(use.label, systemImage: use.icon).tag(use)
                            }
                        }
                        .onChange(of: realEstateUse) { _, newValue in
                            if newValue.hasRent { incomeKind = .rent }
                            // 전세·반전세는 지분이 묶이고 보증금만 유동 → 지분을 묶임으로.
                            if newValue.hasDeposit { liquidity = .locked }
                        }
                    } header: {
                        Text("이용 형태")
                    } footer: {
                        Text(realEstateUseHint)
                            .font(.caption)
                    }
                }

                // 유동성(쓸 수 있는 돈 ↔ 묶인 돈) 토글은 기본 노출 — 자주 바꾸는 값이라
                // 세부 설정을 펼치지 않아도 보이게 한다. 전세·반전세(보증금 자동 분리)만 숨김.
                if !isDebt && !(assetClass == .realEstate && realEstateUse.hasDeposit) {
                    Section {
                        Picker("유동성", selection: $liquidity) {
                            ForEach(Liquidity.allCases) { l in Text(l.label).tag(l) }
                        }
                        .pickerStyle(.segmented)
                    } header: {
                        Text("쓸 수 있는 돈인가요?")
                    } footer: {
                        Text(liquidity == .liquid
                             ? "현금화해서 바로 쓸 수 있는 자산입니다. ‘쓸 수 있는 돈’에 포함됩니다."
                             : "실거주 부동산·연금·보험처럼 당장 쓸 수 없는 자산입니다. 총자산엔 잡히지만 ‘쓸 수 있는 돈’에서는 빠집니다.")
                            .font(.caption)
                    }
                }

                // 티커를 넣었거나 세부 설정을 펼치면 시세 자동(수량·불러오기)을 노출.
                if assetClass.supportsAutoPrice && (showAdvanced || !symbol.isEmpty) {
                    Section {
                        Toggle(isOn: $auto) {
                            Label("시세 자동", systemImage: "antenna.radiowaves.left.and.right")
                        }
                        .tint(Theme.accent)
                        if auto {
                            quantityInputs
                            fetchControls
                        }
                    } header: {
                        Text("시세")
                    } footer: {
                        if auto { Text(autoHint).font(.caption) }
                    }
                }

                Section(isDebt ? "남은 빚" : "평가액") {
                    if auto {
                        AdaptiveRow {
                            Text("현재 평가액")
                        } trailing: {
                            Text("\(Fmt.krw(Double(amount) ?? 0))원")
                                .font(.system(.body, design: .rounded).weight(.semibold))
                                .foregroundStyle(Theme.accentText)
                        }
                        if !status.isEmpty {
                            Text(status)
                                .font(.caption)
                                .foregroundStyle(failed ? Theme.negative : Theme.textSecond)
                        }
                    } else {
                        TextField(isDebt ? "남은 대출 잔액 (원)" : "금액 (원)", text: $amount.commaGrouped)
                            .keyboardType(.numberPad)
                        // 타이핑 대신 좌우 스와이프로 금액을 조절 — 5,000만 → 2,500만
                        // 같은 굵직한 변경을 몇 번 미는 걸로 끝낸다.
                        AmountScrubber(value: $amount)
                        if let v = Double(amount), v > 0 {
                            Text(isDebt ? "순자산에서 −\(Fmt.krwBoth(v)) 차감됩니다."
                                        : "= \(Fmt.krwBoth(v))")
                                .font(.caption)
                                .foregroundStyle(isDebt ? Theme.negative : Theme.textSecond)
                        }
                    }
                    portfolioShareReadout
                }

                // 투자 자산(주식·펀드·코인·부동산 등)은 구매가격(투자 원금)을 기본 노출.
                // 평가액과 따로 관리하고, 평가 손익을 자동 계산한다.
                if !isDebt && assetClass.tracksCostBasis {
                    costBasisSection
                }

                // 주식·펀드·코인은 매매 원장을 둔다 — 언제 몇 주를 얼마에 샀는지
                // 한 줄씩 남기면 보유 수량·투자 원금·평단이 거기서 계산된다.
                if asset != nil && supportsBuyMore {
                    tradeSection
                }

                // 살 때 정하는 매도 원칙 — 목표가·고점 대비 하락. 닿으면 팔라고 알린다.
                if SellWatch.supports(assetClass) {
                    sellRuleSection
                    reentryRuleSection
                }

                // 간단 입력(새 자산 기본): 여기까지만 — 종류·이름·금액이면 끝.
                // 나머지는 종류별 기본값이 자동 적용되고, 펼치면 모두 입력 가능.
                if !showAdvanced {
                    Section {
                        Button {
                            withAnimation { showAdvanced = true }
                        } label: {
                            HStack {
                                Label("세부 설정 입력", systemImage: "slider.horizontal.3")
                                    .font(.subheadline)
                                Spacer()
                                Image(systemName: "chevron.down")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.textSecond)
                            }
                        }
                    } footer: {
                        Text(isDebt
                             ? "월 이자·상환액은 ‘세부 설정’에서 입력할 수 있어요."
                             : "유동성·소득·시세 자동 등은 종류에 맞게 자동 설정돼요. 바꾸고 싶을 때만 펼치면 됩니다. 저장 후 자산을 눌러도 수정할 수 있어요.")
                            .font(.caption)
                    }
                } else if isDebt {
                    debtInterestSection
                } else if assetClass == .realEstate {
                    // 부동산은 이용형태에 따라 보증금/월세가 갈린다. (구매가격은 위에 노출됨)
                    if realEstateUse.hasDeposit { depositSection }
                    if realEstateUse.hasRent { incomeSection }
                } else {
                    // 소득/현금흐름만. (구매가격은 위에서 이미 노출됨)
                    if !availableIncomeKinds.isEmpty { incomeSection }
                }

                if !history.isEmpty {
                    Section("이 자산의 추이") {
                        historyChart
                    }
                }

                if asset != nil {
                    Section {
                        Button("이 자산 삭제", role: .destructive) { confirmingDelete = true }
                            .confirmationDialog("이 자산을 지울까요?", isPresented: $confirmingDelete,
                                                titleVisibility: .visible) {
                                Button("자산 삭제", role: .destructive) { deleteAsset() }
                                Button("취소", role: .cancel) {}
                            } message: {
                                Text("매매 내역도 함께 지워져요. 지난 기록은 남습니다. 되돌릴 수 없어요.")
                            }
                    }
                }
            }
            .navigationTitle(asset == nil
                             ? (lockedClass ? "\(lockedTitle) 추가" : "자산 추가")
                             : "자산 편집")
            .navigationBarTitleDisplayMode(.inline)
            .scrollIndicators(.hidden)
            .keyboardDismissable()
            .task { await autofillDividendIfNeeded() }
            .proPaywall($paywallFeature)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("저장", systemImage: "checkmark") { save() } }
            }
        }
    }

    // 티커가 있는 주식·ETF인데 배당이 아직 없으면, 편집기를 열 때 배당률을 자동 조회해
    // 채운다(저장하면 반영). 단가는 저장된 시세, 없으면 평가액÷수량으로 추정.
    private func autofillDividendIfNeeded() async {
        guard assetClass == .stocks || assetClass == .fund,
              !symbol.trimmingCharacters(in: .whitespaces).isEmpty,
              (Double(monthlyIncome) ?? 0) == 0,
              (Double(annualYieldPct) ?? 0) == 0 else { return }
        let qty = Double(quantity) ?? 0
        let unit = unitPriceKRW > 0 ? unitPriceKRW : (qty > 0 ? (Double(amount) ?? 0) / qty : 0)
        guard unit > 0,
              let perShare = try? await PriceService.annualDividendKRWPerShare(
                assetClass: assetClass, symbol: symbol, currency: currency),
              perShare > 0 else { return }
        let yieldPct = perShare / unit * 100
        guard yieldPct > 0 else { return }
        incomeKind = .dividend
        annualYieldPct = Fmt.trimNumber(yieldPct)
    }

    private var namePlaceholder: String {
        switch assetClass {
        case .stocks:     return String(localized: "이름 (예: 삼성전자, Apple)")
        case .fund:       return String(localized: "이름 (예: KODEX 200, SPY)")
        case .crypto:     return String(localized: "이름 (예: 비트코인)")
        case .realEstate: return String(localized: "아파트명 (예: 래미안)")
        case .jeonse:     return String(localized: "이름 (예: 우리집 전세)")
        case .pension:    return String(localized: "이름 (예: 국민연금, IRP)")
        case .debt:       return String(localized: "이름 (예: 주택담보대출, 신용대출)")
        default:          return String(localized: "이름")
        }
    }

    private var isDebt: Bool { assetClass == .debt }

    // 이 자산과 같은 편(자산/부채)에서, 편집 중인 자산을 뺀 나머지 합.
    private var otherSameSideTotal: Double {
        allAssets
            .filter { $0.isDebt == isDebt && $0.key != asset?.key }
            .reduce(0) { $0 + abs($1.netValue) }
    }

    // 입력 중인 금액이 전체(자산 또는 부채)에서 차지하는 금액·비중을 실시간 표시.
    @ViewBuilder
    private var portfolioShareReadout: some View {
        let thisAmount = abs(Double(amount) ?? 0)
        let others = otherSameSideTotal
        let total = others + thisAmount
        let pct = total > 0 ? thisAmount / total : 0
        let sideLabel = isDebt ? String(localized: "전체 부채") : String(localized: "전체 자산")
        let tint = isDebt ? Theme.negative : Theme.accent
        AdaptiveRow {
            Text("현재 \(sideLabel)")
                .font(.caption).foregroundStyle(Theme.textSecond)
        } trailing: {
            Text("\(Fmt.krw(others))원")
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
        }
        if thisAmount > 0 {
            AdaptiveRow {
                Text("이 자산 포함 시")
                    .font(.caption).foregroundStyle(Theme.textSecond)
            } trailing: {
                Text("\(Fmt.krw(thisAmount))원 · \(sideLabel)의 \(Fmt.percent(pct, fraction: 1))")
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(tint)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.hairline)
                    Capsule().fill(tint)
                        .frame(width: max(2, geo.size.width * min(pct, 1)))
                }
            }
            .frame(height: 6)
        }
    }

    // 고정된 종류의 표시명 — 직접 입력이면 사용자 라벨.
    private var lockedTitle: String {
        assetClass == .custom && !customLabel.isEmpty ? customLabel : assetClass.label
    }

    private var realEstateUseHint: String {
        switch realEstateUse {
        case .residence:  return String(localized: "내가 사는 집입니다. 현금흐름 없이 평가액만 잡힙니다.")
        case .jeonse:     return String(localized: "전세를 줬습니다. 받은 보증금은 현금(유동)으로 인식됩니다.")
        case .wolse:      return String(localized: "월세를 줬습니다. 매달 월세가 현금흐름으로 잡힙니다.")
        case .semiJeonse: return String(localized: "반전세입니다. 보증금(현금) + 월세(현금흐름) 둘 다 입력하세요.")
        }
    }

    private var autoHint: String {
        switch assetClass {
        case .crypto:        return String(localized: "업비트 시세로 자동 계산됩니다 (키 불필요).")
        case .stocks, .fund: return currency == "USD" ? String(localized: "Finnhub 시세 + 실시간 환율로 환산합니다.") : String(localized: "Yahoo Finance 시세로 계산합니다 (키 불필요).")
        case .realEstate:    return String(localized: "법정동코드 + 아파트명으로 국토부 최근 실거래가를 조회합니다.")
        default:          return ""
        }
    }

    // Live preview of monthly cash flow from the editor's current inputs.
    private var previewMonthlyIncome: Double {
        let direct = Double(monthlyIncome) ?? 0
        if direct > 0 { return direct }
        let yield = Double(annualYieldPct) ?? 0
        let value = Double(amount) ?? 0
        if yield > 0 { return value * yield / 100 / 12 }
        return 0
    }

    // 부채가 매달 가져가는 돈 (이자/상환). 월 직접 입력 또는 연 이자율 × 잔액.
    private var debtInterestSection: some View {
        Section {
            TextField("월 이자/상환액 (원)", text: $monthlyIncome.commaGrouped)
                .keyboardType(.numberPad)
            TextField("또는 연 이자율 (%)", text: $annualYieldPct.asciiNumber)
                .keyboardType(.decimalPad)
            if previewMonthlyIncome > 0 {
                AdaptiveRow {
                    Text("매달 빠져나가는 돈")
                } trailing: {
                    Text("−\(Fmt.krw(previewMonthlyIncome))원")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.negative)
                }
                Text("연 −\(Fmt.wonKo(previewMonthlyIncome * 12))")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecond)
            }
        } header: {
            Text("이자 / 상환 (매달 나가는 돈)")
        } footer: {
            Text("매달 갚는 이자(또는 원리금)를 넣으면 ‘부채가 가져가는 돈’으로 현금흐름에 반영됩니다.")
                .font(.caption)
        }
    }

    // 취득가 대비 평가 차익 — 자산이 값이 올라서 만든 부가가치.
    private var costBasisSection: some View {
        Section {
            if hasTrades {
                // 매매 내역이 진실의 원천 — 원금은 거기서 나온 값이라 직접 수정 금지.
                HStack {
                    Text("투자 원금")
                    Spacer()
                    Text("\(Fmt.krw(Double(costBasis) ?? 0))원")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textSecond)
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecond)
                }
            } else {
                TextField("투자 원금 (산 가격, 원)", text: $costBasis.commaGrouped)
                    .keyboardType(.numberPad)
                MoneyReadout(amount: costBasis)
            }
            if let cb = Double(costBasis), cb > 0 {
                let cur = Double(amount) ?? 0
                AdaptiveRow {
                    Text("현재 평가액")
                } trailing: {
                    Text("\(Fmt.krw(cur))원")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                }
                let g = cur - cb
                AdaptiveRow {
                    Text("평가 손익")
                } trailing: {
                    Text("\(g >= 0 ? "+" : "-")\(Fmt.krw(abs(g)))원 (\(g >= 0 ? "+" : "-")\(Fmt.percent(abs(g / cb), fraction: 1)))")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(g >= 0 ? Theme.positive : Theme.negative)
                }
            }
        } header: {
            Text("투자 원금 · 평가 손익")
        } footer: {
            Text(hasTrades
                 ? "투자 원금과 보유 수량은 아래 ‘매매 내역’에서 자동으로 계산돼요. 평가액은 시세나 위 ‘평가액’ 칸을 따르고, 둘의 차이가 평가 손익입니다."
                 : "투자 원금(산 가격)은 그대로 두고, 평가액은 시세에 따라 바뀝니다. 둘의 차이가 평가 손익이에요. 평가액은 위 ‘평가액’ 칸 또는 시세 자동으로 갱신돼요.")
                .font(.caption)
        }
    }

    // --- 매도 원칙 ---
    private var avgBuyPrice: Double {
        if hasTrades { return ledger.avgPrice }
        let q = Double(quantity) ?? 0
        let cb = Double(costBasis) ?? 0
        return q > 0 && cb > 0 ? cb / q : 0
    }

    private var sellRuleSection: some View {
        Section {
            TextField("이 가격이 되면 판다 (1\(buyUnitLabel)당, 원)", text: $sellTarget.commaGrouped)
                .keyboardType(.numberPad)
            if let t = Double(sellTarget), t > 0 {
                let avg = avgBuyPrice
                let cur = unitPriceKRW
                Text([avg > 0 ? String(localized: "평단보다 \(t >= avg ? "+" : "−")\(Fmt.percent(abs(t / avg - 1), fraction: 1))") : nil,
                      cur > 0 ? String(localized: "지금 \(Fmt.krw(cur))원") : nil]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecond)
            }
            Picker("고점에서 빠지면 팔기", selection: $stopPct) {
                ForEach(SellWatch.stopChoices, id: \.self) { p in
                    Text(p == 0 ? "알리지 않음" : "\(Fmt.number(p))% 빠지면").tag(p)
                }
            }
            if let a = asset, a.peakUnitPrice > 0, stopPct > 0 {
                AdaptiveRow {
                    Text("지금까지 고점")
                } trailing: {
                    Text("\(Fmt.krw(a.peakUnitPrice))원 · \(Fmt.krw(a.peakUnitPrice * (1 - stopPct / 100)))원 아래면 알림")
                        .font(.system(.footnote, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textSecond)
                }
            }
            if !auto {
                Label("시세 자동을 켜야 알림이 와요. 위에서 종목코드·티커를 넣어 주세요.",
                      systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(Theme.accentText)
            }
        } header: {
            Text("매도 원칙")
        } footer: {
            Text("오를 땐 알리지 않아요. 고점에서 정한 만큼 빠지거나 목표가에 닿으면 ‘지금 팔 때’라고 알려 드려요. 앱을 열 때와, 앱이 쉬는 동안 iOS가 허락할 때(보통 몇 시간 간격) 시세를 확인해요 — 실시간 감시는 아니에요.")
                .font(.caption)
        }
    }

    // --- 다시 사는 원칙 ---
    private var reentryRuleSection: some View {
        Section {
            Picker("판 뒤 저점에서 오르면 사기", selection: $reentryPct) {
                ForEach(SellWatch.reentryChoices, id: \.self) { p in
                    Text(p == 0 ? "알리지 않음" : "\(Fmt.number(p))% 오르면").tag(p)
                }
            }
            if reentryPct > 0 {
                Picker("나머지를 더 사는 간격", selection: $reentryStepPct) {
                    ForEach(SellWatch.reentryStepChoices, id: \.self) { p in
                        Text("\(Fmt.number(p))%마다").tag(p)
                    }
                }
                if let a = asset, let st = SellWatch.reentryStatus(a) {
                    ReentryProgressText(status: st)
                        .font(.body)
                        .foregroundStyle(Theme.textSecond)
                }
            }
        } header: {
            Text("다시 사는 원칙")
        } footer: {
            Text("다 팔았거나 아직 안 산 종목(수량 0)은 그 뒤 가장 낮은 값을 기억해요. 거기서 정한 만큼 오르면 3분의 1을, 그 값보다 간격만큼 더 오를 때마다 3분의 1씩 더 사라고 알려 드려요. 신호를 받고도 사지 않은 채 저점을 다시 깨면 처음부터 다시 지켜봐요.")
                .font(.body)
        }
    }

    // --- 매매 원장 (언제 몇 주를 얼마에 샀는지) ---
    private var supportsBuyMore: Bool {
        assetClass == .stocks || assetClass == .fund || assetClass == .crypto
    }

    private var buyUnitLabel: String { assetClass == .crypto ? String(localized: "개") : String(localized: "shares.unit", defaultValue: "주") }

    // 편집 중인 원장을 재생한 결과 — 보유 수량·투자 원금·평단·실현손익.
    private var ledger: TradeLedger { TradeLedger.replay(tradeRows) }
    private var hasTrades: Bool { !tradeRows.isEmpty }

    // 입력 중인 거래의 금액 — 수량 × 단가가 있으면 그 곱, 없으면 직접 입력한 금액.
    private var tradeAmount: Double {
        let q = Double(tradeQty) ?? 0
        let p = Double(tradePrice) ?? 0
        if q > 0, p > 0 { return q * p }
        return Double(tradeAmountText) ?? 0
    }

    private var tradeSection: some View {
        Section {
            if hasTrades {
                let l = ledger
                HStack {
                    Text("지금 보유")
                    Spacer()
                    Text(l.quantity > 0
                         ? "\(Fmt.number(l.quantity))\(buyUnitLabel) · 평단 \(Fmt.krw(l.avgPrice))원"
                         : "없음 (전량 매도)")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.accentText)
                }
                AdaptiveRow {
                    Text("투자 원금")
                } trailing: {
                    Text("\(Fmt.krw(l.costBasis))원")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                }
                if l.realized != 0 {
                    AdaptiveRow {
                        Text("실현 손익")
                    } trailing: {
                        Text("\(l.realized >= 0 ? "+" : "−")\(Fmt.krw(abs(l.realized)))원")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(l.realized >= 0 ? Theme.positive : Theme.negative)
                    }
                }
            }

            // 최근 거래가 위로. 스와이프로 삭제.
            ForEach(tradeRows.sorted { $0.date > $1.date }) { row in
                Button { beginEditing(row) } label: { tradeRowView(row) }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button(role: .destructive) {
                            tradeRows.removeAll { $0.id == row.id }
                        } label: { Label("삭제", systemImage: "trash") }
                    }
            }

            if !pro.access.allows(ProFeature.tradeLedger.rawValue) {
                // 무료 — 이미 적힌 거래는 보고 지울 수 있지만, 새 거래는 Plus 에서.
                Button {
                    AppUsage.log(.paywallShown)
                    paywallFeature = .tradeLedger
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("매매 원장은 Plus 기능이에요", systemImage: "lock.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.accentText)
                        Text(ProFeature.tradeLedger.leeoDetail)
                            .font(.body)
                            .foregroundStyle(Theme.textSecond)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else if showTradeForm {
                tradeForm
            } else {
                Button {
                    tradeDate = Date()
                    withAnimation { showTradeForm = true }
                } label: {
                    Label("거래 추가", systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accentText)
                }
            }

            // 원장을 처음 쓰기 시작할 때 — 이미 들고 있던 몫을 한 줄로 옮겨 담는다.
            if pro.access.allows(ProFeature.tradeLedger.rawValue),
               !hasTrades, openingQuantity > 0 || openingCost > 0 {
                Button {
                    seedOpeningTrade()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("지금 보유분을 ‘최초 매수’로 넣기", systemImage: "tray.and.arrow.down.fill")
                            .font(.subheadline.weight(.semibold))
                        Text(openingSummary)
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecond)
                    }
                }
            }
        } header: {
            Text("매매 내역")
        } footer: {
            if hasTrades {
                Text(currency == "USD"
                     ? "금액은 원화 환산으로 넣으세요. 보유 수량·투자 원금·평단은 이 내역에서 자동으로 계산됩니다(평균단가법)."
                     : "보유 수량·투자 원금·평단은 이 내역에서 자동으로 계산됩니다(평균단가법). 평가액은 시세나 위 ‘평가액’ 칸을 따릅니다.")
                    .font(.caption)
            } else {
                Text("살 때마다 한 줄씩 남겨두면 지금 몇 \(buyUnitLabel)인지, 언제 얼마에 샀는지 그대로 남아요.")
                    .font(.caption)
            }
        }
    }

    private func tradeRowView(_ row: TradeRow) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.tradeDateText(row.date))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(row.quantity > 0
                     ? "\(row.kind.label) \(Fmt.number(row.quantity))\(buyUnitLabel) · \(buyUnitLabel)당 \(Fmt.krw(row.unitPrice))원"
                     : "\(row.kind.label) · 금액만 기록")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecond)
            }
            Spacer()
            Text("\(row.kind == .buy ? "+" : "−")\(Fmt.krw(row.amount))원")
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(row.kind == .buy ? Theme.rise : Theme.fall)
        }
    }

    private var tradeForm: some View {
        Group {
            Picker("", selection: $tradeKind) {
                ForEach(TradeKind.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            // 살 때는 지금 시장 분위기를 한 줄로 — 공포에 나눠 사고, 탐욕에 크게 사지 않게.
            if tradeKind == .buy { MarketMoodRow() }
            DatePicker("날짜", selection: $tradeDate, displayedComponents: .date)
            TextField("수량 (\(buyUnitLabel))", text: $tradeQty.asciiNumber)
                .keyboardType(.decimalPad)
            TextField("\(buyUnitLabel)당 단가 (원)", text: $tradePrice.commaGrouped)
                .keyboardType(.numberPad)
            // 수량·단가를 모르면 금액만 남겨도 된다(원금은 맞고 평단만 안 나옴).
            if (Double(tradeQty) ?? 0) <= 0 || (Double(tradePrice) ?? 0) <= 0 {
                TextField("또는 거래 금액만 (원)", text: $tradeAmountText.commaGrouped)
                    .keyboardType(.numberPad)
            }
            if tradeAmount > 0 {
                AdaptiveRow {
                    Text("\(tradeKind.label) 금액")
                } trailing: {
                    Text("\(Fmt.krw(tradeAmount))원")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                }
            }
            HStack {
                Button {
                    withAnimation { resetTradeForm() }
                } label: {
                    Text("취소").font(.subheadline).foregroundStyle(Theme.textSecond)
                }
                .buttonStyle(.borderless)
                Spacer()
                Button {
                    addTrade()
                } label: {
                    Label(editingTradeID == nil ? "기록" : "수정",
                          systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .disabled(tradeAmount <= 0)
            }
        }
    }

    private static func tradeDateText(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = .gregorian
        f.setLocalizedDateFormatFromTemplate("yyyyMMdd")
        return f.string(from: date)
    }

    // 원장을 쓰기 전부터 들고 있던 몫 — '최초 매수' 한 줄로 옮겨 담을 값.
    private var openingQuantity: Double { Double(quantity) ?? 0 }
    private var openingCost: Double {
        let cb = Double(costBasis) ?? 0
        return cb > 0 ? cb : (Double(amount) ?? 0)
    }
    private var openingSummary: String {
        let qty = openingQuantity > 0 ? "\(Fmt.number(openingQuantity))\(buyUnitLabel) · " : ""
        return String(localized: "\(qty)\(Fmt.krw(openingCost))원으로 시작한 걸로 남겨요 (날짜·금액은 나중에 고칠 수 있어요)")
    }

    private func seedOpeningTrade() {
        let cost = openingCost
        guard cost > 0 || openingQuantity > 0 else { return }
        withAnimation {
            tradeRows.append(TradeRow(date: asset?.createdAt ?? Date(), kind: .buy,
                                      quantity: openingQuantity, amount: cost))
        }
    }

    // 기존 거래를 눌렀을 때 — 그 값을 폼에 채워 수정 모드로 들어간다.
    private func beginEditing(_ row: TradeRow) {
        editingTradeID = row.id
        tradeKind = row.kind
        tradeDate = row.date
        tradeQty = row.quantity > 0 ? Fmt.trimNumber(row.quantity) : ""
        tradePrice = row.quantity > 0 ? String(Int(row.unitPrice.rounded())) : ""
        tradeAmountText = row.quantity > 0 ? "" : String(Int(row.amount.rounded()))
        withAnimation { showTradeForm = true }
    }

    // 거래 한 줄을 원장에 넣거나 고친다. 보유 수량·투자 원금은 원장을 다시 재생해 맞추고,
    // 평가액은 — 새 거래일 때만 — 시세 자동이면 수량 × 단가로, 아니면 거래 금액만큼 움직인다.
    // (지난 거래를 고칠 때 평가액까지 건드리면 지금 시세와 어긋나므로 그대로 둔다.)
    private func addTrade() {
        let cost = tradeAmount
        guard cost > 0 else { return }
        let qty = Double(tradeQty) ?? 0
        let isEditing = editingTradeID != nil
        withAnimation {
            if let id = editingTradeID, let idx = tradeRows.firstIndex(where: { $0.id == id }) {
                tradeRows[idx] = TradeRow(id: id, date: tradeDate, kind: tradeKind,
                                          quantity: qty, amount: cost)
            } else {
                tradeRows.append(TradeRow(date: tradeDate, kind: tradeKind,
                                          quantity: qty, amount: cost))
            }
        }

        let l = TradeLedger.replay(tradeRows)
        quantity = l.quantity > 0 ? Fmt.trimNumber(l.quantity) : ""
        costBasis = String(Int(l.costBasis.rounded()))
        if auto, unitPriceKRW > 0, l.quantity > 0 {
            amount = String(Int((l.quantity * unitPriceKRW).rounded()))
        } else if !isEditing {
            let delta = tradeKind == .buy ? cost : -cost
            amount = String(Int(max(0, (Double(amount) ?? 0) + delta).rounded()))
        }
        resetTradeForm()
    }

    private func resetTradeForm() {
        editingTradeID = nil
        tradeQty = ""
        tradePrice = ""
        tradeAmountText = ""
        tradeKind = .buy
        showTradeForm = false
    }

    // One-tap yield presets so dividends don't have to be entered won-by-won.
    // Selecting a chip sets the annual yield %, and the dividend is derived from
    // the (often auto-priced) value — no manual amount entry needed.
    private var yieldPresets: [(label: String, pct: Double)] {
        switch incomeKind {
        case .dividend:
            return [(String(localized: "코스피 2%"), 2), ("S&P500 1.5%", 1.5), (String(localized: "고배당 ETF 4.5%"), 4.5), (String(localized: "무배당 0%"), 0)]
        case .interest:
            return [(String(localized: "예금 3%"), 3), ("0%", 0)]
        case .staking:
            return [("ETH 3.5%", 3.5), ("0%", 0)]
        default:
            return []
        }
    }

    private func isSelectedPreset(_ pct: Double) -> Bool {
        (Double(monthlyIncome) ?? 0) == 0 && (Double(annualYieldPct) ?? -1) == pct
    }

    private var yieldPresetChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(yieldPresets, id: \.label) { preset in
                    let selected = isSelectedPreset(preset.pct)
                    Button {
                        // Yield-driven: clear any direct amount so the % takes effect.
                        annualYieldPct = Fmt.trimNumber(preset.pct)
                        monthlyIncome = ""
                    } label: {
                        Text(preset.label)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(selected ? Theme.accent.opacity(0.2) : Theme.surfaceHigh)
                            .foregroundStyle(selected ? Theme.accentText : Theme.textPrimary)
                            .clipShape(Capsule())
                            .overlay(
                                Capsule().stroke(selected ? Theme.accent.opacity(0.6) : Theme.hairline,
                                                 lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
    }

    // 이 자산 종류가 만들 수 있는 소득 유형들. 부동산은 월세 전용.
    private var availableIncomeKinds: [IncomeKind] {
        assetClass == .realEstate ? [.rent] : assetClass.incomeKinds
    }

    // 소득 유형에 맞춘 입력 칸 이름.
    private var incomeAmountLabel: String {
        switch incomeKind {
        case .rent:     return String(localized: "월세 (원)")
        case .pension:  return String(localized: "월 연금 수령액 (원)")
        case .interest: return String(localized: "월 이자 (원)")
        case .dividend: return String(localized: "월 배당 (원)")
        case .staking:  return String(localized: "월 스테이킹 보상 (원)")
        default:        return String(localized: "월 소득 (원)")
        }
    }

    // 월세·배당·이자·연금·스테이킹 등 자산이 만들어내는 현금흐름.
    private var incomeSection: some View {
        Section {
            // 선택지가 둘 이상일 때만 유형 선택을 보여준다(연금·월세는 단일).
            if availableIncomeKinds.count > 1 {
                Picker("소득 유형", selection: $incomeKind) {
                    ForEach(availableIncomeKinds) { kind in Text(kind.label).tag(kind) }
                }
            }
            if incomeKind != .none {
                if !yieldPresets.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(incomeKind == .interest ? "빠른 이자율 선택" : "빠른 배당률 선택")
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecond)
                        yieldPresetChips
                    }
                }
                TextField(incomeAmountLabel, text: $monthlyIncome.commaGrouped)
                    .keyboardType(.numberPad)
                TextField("또는 연 수익률 (%)", text: $annualYieldPct.asciiNumber)
                    .keyboardType(.decimalPad)
                if previewMonthlyIncome > 0 {
                    AdaptiveRow {
                        Text("예상 현금흐름")
                    } trailing: {
                        Text("월 \(Fmt.krw(previewMonthlyIncome))원 · 연 \(Fmt.krw(previewMonthlyIncome * 12))원")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(Theme.positive)
                    }
                }
            }
        } header: {
            Text("소득 / 현금흐름")
        } footer: {
            if incomeKind != .none, !incomeKind.yieldHint.isEmpty {
                Text("월 소득을 직접 넣거나 연 수익률(%)을 넣으면 평가액 기준으로 계산됩니다. 참고 수익률 — \(incomeKind.yieldHint)")
                    .font(.caption)
            }
        }
    }

    // --- 세부 종목 할당 ---
    private var detailAllocated: Double {
        detailDrafts.reduce(0) { $0 + (Double($1.amount) ?? 0) }
    }
    private var detailRemaining: Double { (Double(amount) ?? 0) - detailAllocated }

    // 평가액(예: 주식 3,000만원)을 종목별로 쪼개 할당하는 섹션. 합계와 남은
    // 금액을 보여줘서 3,000만 중 얼마가 어디에 들어가 있는지 한눈에 보인다.
    private var detailSection: some View {
        Section {
            ForEach($detailDrafts) { $d in
                HStack(spacing: 6) {
                    TextField("종목명", text: $d.name)
                    TextField("금액", text: $d.amount.commaGrouped)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .font(.system(.body, design: .rounded))
                        .frame(maxWidth: 130)
                    Text("원").foregroundStyle(Theme.textSecond)
                }
            }
            .onDelete { detailDrafts.remove(atOffsets: $0) }

            // 새 종목 추가 행.
            HStack(spacing: 6) {
                TextField("종목 추가 (예: 삼성전자)", text: $newDetailName)
                TextField("금액", text: $newDetailAmount.commaGrouped)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .font(.system(.body, design: .rounded))
                    .frame(maxWidth: 130)
                Button {
                    addDetailDraft()
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(canAddDetail ? Theme.accentText : Theme.textSecond.opacity(0.4))
                }
                .buttonStyle(.borderless)
                .disabled(!canAddDetail)
            }

            if !detailDrafts.isEmpty {
                HStack {
                    Text("할당 \(Fmt.krw(detailAllocated))원")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecond)
                    Spacer()
                    Text(detailRemaining >= 0
                         ? "남음 \(Fmt.krw(detailRemaining))원"
                         : "초과 \(Fmt.krw(-detailRemaining))원")
                        .font(.system(.caption, design: .rounded).weight(.semibold))
                        .foregroundStyle(detailRemaining >= 0 ? Theme.positive : Theme.negative)
                }
            }
        } header: {
            Text("세부 종목 (선택)")
        } footer: {
            if detailDrafts.isEmpty {
                Text("평가액을 종목별로 쪼개 관리할 수 있어요. 예) 주식 3,000만원 → 삼성전자 1,000만 + 애플 2,000만.")
                    .font(.caption)
            } else if detailRemaining < 0 {
                Text("종목 합계가 평가액보다 커요. 평가액을 올리거나 종목 금액을 줄여주세요.")
                    .font(.caption)
                    .foregroundStyle(Theme.negative)
            }
        }
    }

    private var canAddDetail: Bool {
        !newDetailName.trimmingCharacters(in: .whitespaces).isEmpty
            && (Double(newDetailAmount) ?? 0) > 0
    }

    private func addDetailDraft() {
        guard canAddDetail else { return }
        detailDrafts.append(DetailDraft(name: newDetailName.trimmingCharacters(in: .whitespaces),
                                        amount: newDetailAmount))
        newDetailName = ""
        newDetailAmount = ""
    }

    // 전세를 주고 받은 보증금 → 보유 현금(유동) + 부동산 지분(묶임)으로 분리 인식.
    private var depositSection: some View {
        Section {
            TextField("전세 보증금 (받은 금액, 원)", text: $depositReceived.commaGrouped)
                .keyboardType(.numberPad)
            if let dep = Double(depositReceived), dep > 0 {
                let value = Double(amount) ?? 0
                let cash = min(dep, value)
                let equity = value - cash
                Text("= \(Fmt.krwBoth(dep))")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecond)

                Toggle("받은 보증금을 쓸 수 있는 돈(유동)에 포함", isOn: $depositLiquid)
                    .font(.subheadline)
                    .tint(Theme.accent)

                Text("이 자산의 구성")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecond)
                compositionRow(depositLiquid ? String(localized: "보유 현금 (유동)") : String(localized: "보유 현금 (묶임)"),
                               symbol: depositLiquid ? "banknote.fill" : "lock.fill",
                               value: cash,
                               tint: depositLiquid ? Theme.positive : Theme.textSecond)
                compositionRow(String(localized: "\(assetClass.label) 지분 (묶임)"),
                               symbol: "lock.fill", value: equity, tint: Theme.textSecond)
                AdaptiveRow {
                    Text("총자산 기여")
                } trailing: {
                    Text("\(Fmt.krw(value))원")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.accentText)
                }
            }
        } header: {
            Text("전세 보증금")
        } footer: {
            Text(depositLiquid
                 ? "받은 보증금은 언젠가 돌려줘야 하지만 지금은 현금으로 보유 중이라, 총자산은 평가액 그대로입니다. 단지 구성이 ‘현금 + 부동산 지분’으로 나뉘어, 실거주(전액 묶임)와 달리 쓸 수 있는 현금이 생깁니다."
                 : "보증금을 이미 다른 곳에 쓰셨다면 끄세요. 총자산(평가액)은 그대로지만, ‘쓸 수 있는 돈(유동)’에는 보증금이 포함되지 않습니다.")
                .font(.caption)
        }
    }

    private func compositionRow(_ title: String, symbol: String, value: Double, tint: Color) -> some View {
        HStack {
            Label(title, systemImage: symbol)
                .font(.subheadline)
            Spacer()
            Text("\(Fmt.krw(value))원")
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(tint)
        }
    }

    // 티커·종목코드(선택) 섹션 — 넣으면 시세 자동을 켜고 현재가를 불러올 수 있다고 안내.
    @ViewBuilder
    private var tickerSection: some View {
        if assetClass.supportsAutoPrice {
            Section {
                switch assetClass {
                case .stocks, .fund:
                    Picker("시장", selection: $currency) {
                        Text("국내").tag("KRW")
                        Text("미국").tag("USD")
                    }
                    .pickerStyle(.segmented)
                    TextField(currency == "USD" ? "티커 (예: AAPL, SPY)" : "종목코드 6자리 (예: 005930, 069500)",
                              text: $symbol)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)   // 영문 티커·숫자 코드 모두 입력 가능
                        .focused($tickerFocused)
                case .crypto:
                    TextField("코인 심볼 (예: BTC)", text: $symbol)
                        .textInputAutocapitalization(.characters)
                        .focused($tickerFocused)
                case .realEstate:
                    TextField("법정동코드 5자리 (예: 11680)", text: $symbol.asciiNumber)
                        .keyboardType(.numberPad)
                default:
                    EmptyView()
                }
                if lookingUpName {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("이름 불러오는 중…").font(.caption).foregroundStyle(Theme.textSecond)
                    }
                }
            } header: {
                Text(assetClass == .realEstate ? "법정동코드 (선택)" : "티커 · 종목코드 (선택)")
            } footer: {
                Text(tickerHint).font(.caption)
            }
            .onChange(of: symbol) { _, new in
                // 코드가 채워지면 시세 자동을 켜서 현재가를 불러올 수 있게 한다.
                if !new.trimmingCharacters(in: .whitespaces).isEmpty { auto = true }
            }
            .onChange(of: tickerFocused) { _, focused in
                // 칸을 떠나면(blur) API로 종목 이름을 조회해 이름 칸을 채운다.
                if !focused { Task { await autofillName() } }
            }
        }
    }

    // 티커·종목코드로 이름을 조회해 이름 칸이 비어 있을 때만 채운다(사용자 입력은 보존).
    private func autofillName() async {
        let sym = symbol.trimmingCharacters(in: .whitespaces)
        guard !sym.isEmpty, name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        lookingUpName = true
        defer { lookingUpName = false }
        if let n = try? await PriceService.lookupName(assetClass: assetClass, symbol: sym,
                                                      currency: currency,
                                                      finnhubKey: settings.finnhubKey),
           !n.isEmpty {
            name = n
        }
    }

    private var tickerHint: String {
        switch assetClass {
        case .stocks, .fund:
            return String(localized: "티커/종목코드(ETF 포함)를 먼저 넣고 칸을 벗어나면 이름이 자동으로 채워지고, ‘시세 자동’으로 현재가도 불러올 수 있어요. 미국=Finnhub, 국내=Yahoo. 비워두면 직접 입력합니다.")
        case .crypto:
            return String(localized: "코인 심볼을 넣고 칸을 벗어나면 이름이 자동으로 채워지고, 업비트 시세로 현재가를 자동 계산해요(키 불필요). 비워두면 직접 입력합니다.")
        case .realEstate:
            return String(localized: "법정동코드를 넣으면 국토부 최근 실거래가를 불러올 수 있어요. 비워두면 금액만 직접 입력합니다.")
        default:
            return ""
        }
    }

    // 시세 자동일 때 입력하는 수량(또는 부동산 안내). 티커·종목코드는 위 tickerSection.
    @ViewBuilder
    private var quantityInputs: some View {
        switch assetClass {
        case .crypto, .stocks, .fund:
            if hasTrades {
                // 매매 내역이 있으면 보유 수량은 그 합계다 — 직접 못 고치게 막고 근거를 보여준다.
                HStack {
                    Text(assetClass == .crypto ? "수량" : "보유 수량")
                    Spacer()
                    Text("\(quantity.isEmpty ? "0" : quantity)\(buyUnitLabel)")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textSecond)
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecond)
                }
            } else if assetClass == .crypto {
                TextField("수량", text: $quantity.asciiNumber)
                    .keyboardType(.decimalPad)
            } else {
                TextField("보유 수량 (주/좌)", text: $quantity.asciiNumber)
                    .keyboardType(.decimalPad)
            }
        case .realEstate:
            Text("아파트명은 위 ‘이름’ 칸, 법정동코드는 위 칸을 사용합니다.")
                .font(.caption)
                .foregroundStyle(Theme.textSecond)
        default:
            EmptyView()
        }
    }

    private var fetchControls: some View {
        HStack {
            Button { Task { await fetch() } } label: {
                Label("시세 불러오기", systemImage: "arrow.down.circle")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderless)
            .disabled(fetching)
            Spacer()
            if fetching { ProgressView() }
        }
    }

    private var historyChart: some View {
        Chart(history, id: \.date) { point in
            LineMark(x: .value("월", point.date), y: .value("평가액", point.amount))
                .foregroundStyle(Theme.accentText)
                .interpolationMethod(.catmullRom)
            AreaMark(x: .value("월", point.date), y: .value("평가액", point.amount))
                .foregroundStyle(
                    LinearGradient(colors: [Theme.accent.opacity(0.25), Theme.accent.opacity(0.02)],
                                   startPoint: .top, endPoint: .bottom)
                )
            PointMark(x: .value("월", point.date), y: .value("평가액", point.amount))
                .foregroundStyle(Theme.accentText)
        }
        .dataAxisLeftToRight()
        .chartYAxis(.hidden)
        .frame(height: 160)
    }

    private func fetch() async {
        fetching = true
        failed = false
        status = String(localized: "불러오는 중…")
        do {
            let qty = Double(quantity) ?? 0
            let result = try await PriceService.autoValue(
                assetClass: assetClass,
                symbol: symbol,
                name: name,
                quantity: qty,
                currency: currency,
                date: Date(),
                finnhubKey: settings.finnhubKey,
                kisAppKey: settings.kisAppKey,
                kisAppSecret: settings.kisAppSecret,
                dataGoKey: settings.dataGoKey
            )
            amount = String(Int(result.amount.rounded()))
            unitPriceKRW = result.unit
            lastPriced = Date()
            failed = false
            if assetClass == .realEstate {
                status = String(localized: "최근 실거래가 반영됨")
            } else {
                status = String(localized: "단가 \(Fmt.krw(result.unit))원 × \(quantity.isEmpty ? "0" : quantity)")
            }
            // 주식·ETF면 예상 배당을 '배당률'로 저장 — 평가액 기준으로 자동 계산되고
            // 평가액이 바뀌어도 따라간다. 사용자가 배당을 직접 안 넣었을 때만.
            if (assetClass == .stocks || assetClass == .fund), result.unit > 0,
               (Double(monthlyIncome) ?? 0) == 0 {
                if let perShare = try? await PriceService.annualDividendKRWPerShare(
                        assetClass: assetClass, symbol: symbol, currency: currency),
                   perShare > 0 {
                    let yieldPct = perShare / result.unit * 100
                    incomeKind = .dividend
                    annualYieldPct = Fmt.trimNumber(yieldPct)
                    status += String(localized: " · 예상 배당률 \(Fmt.trimNumber(yieldPct))% 반영")
                }
            }
        } catch {
            failed = true
            status = String(localized: "실패: \(error.localizedDescription)")
        }
        fetching = false
    }


    @discardableResult
    private func persist() -> Asset {
        // 저장 전에 갖고 있었나 — 다 팔았다가 다시 산 경우 고점을 새로 잡으려고.
        let heldBefore = (asset?.quantity ?? 0) > 0
        let target: Asset
        if let asset {
            target = asset
        } else {
            target = Asset(sortOrder: nextSortOrder)
            context.insert(target)
            AppUsage.log(.assetAdded)
        }
        target.name = name
        target.assetClass = assetClass
        // Keep the custom label only while 직접 입력 is the selected class.
        target.customLabel = assetClass == .custom ? customLabel : ""
        target.amount = Double(amount) ?? 0
        target.quantity = Double(quantity) ?? 0
        target.symbol = symbol
        target.currency = currency
        target.autoPriced = auto
        target.unitPriceKRW = unitPriceKRW
        target.lastPriced = lastPriced
        target.incomeKind = incomeKind
        target.monthlyIncome = Double(monthlyIncome) ?? 0
        target.annualYieldPct = Double(annualYieldPct) ?? 0
        target.depositReceived = Double(depositReceived) ?? 0
        target.depositLiquid = depositLiquid
        target.costBasis = Double(costBasis) ?? 0
        target.realEstateUse = realEstateUse
        target.liquidity = liquidity
        target.sellTargetPrice = SellWatch.supports(assetClass) ? (Double(sellTarget) ?? 0) : 0
        target.trailingStopPct = stopPct
        target.reentryPct = SellWatch.supports(assetClass) ? reentryPct : 0
        target.reentryStepPct = reentryStepPct
        // For real estate, drop values that don't apply to the chosen use type
        // so a switched-away deposit/rent doesn't linger.
        if assetClass == .realEstate {
            if !realEstateUse.hasDeposit { target.depositReceived = 0 }
            if !realEstateUse.hasRent {
                target.monthlyIncome = 0
                target.annualYieldPct = 0
                target.incomeKind = .none
            }
        }
        // 세부 종목 동기화 — 드래프트를 통째로 다시 쓴다 (이름 있는 행만).
        // 입력칸에 적어두고 + 를 안 누른 채 저장해도 종목으로 들어가게 포함.
        var drafts = isDebt ? [] : detailDrafts
        if !isDebt, canAddDetail {
            drafts.append(DetailDraft(name: newDetailName.trimmingCharacters(in: .whitespaces),
                                      amount: newDetailAmount))
        }
        for old in target.detailList { context.delete(old) }
        target.details = drafts.enumerated().compactMap { idx, d in
            let nm = d.name.trimmingCharacters(in: .whitespaces)
            let amt = Double(d.amount) ?? 0
            guard !nm.isEmpty, amt > 0 else { return nil }
            return AssetDetail(name: nm, amount: amt, sortOrder: idx)
        }
        // 매매 원장 동기화 — 세부 종목과 같은 방식으로 통째로 다시 쓴다.
        for old in target.tradeList { context.delete(old) }
        target.trades = supportsBuyMore ? tradeRows.map { r in
            AssetTrade(date: r.date, kind: r.kind, quantity: r.quantity,
                       unitPrice: r.unitPrice, amount: r.amount)
        } : []
        if !target.tradeList.isEmpty { AppUsage.log(.tradeLogged) }
        // 원장이 있으면 보유 수량·투자 원금은 원장을 재생한 값이 진실.
        if supportsBuyMore, !tradeRows.isEmpty {
            let l = TradeLedger.replay(tradeRows)
            target.quantity = l.quantity
            target.costBasis = l.costBasis
        }
        // 다 팔았다가 다시 샀으면 예전 고점은 버리고 새로 잡는다.
        if !heldBefore && target.quantity > 0 {
            target.peakUnitPrice = 0
            target.stopAlertedPeak = 0
        }
        // 다 팔았으면 다시 사는 원칙을 처음부터 — 판 뒤 저점을 새로 잡는다.
        if heldBefore && target.quantity <= 0 {
            SellWatch.resetReentry(target)
        }
        context.saveReporting(String(localized: "자산"))
        // 원칙을 걸었으면 알림 권한을 묻는다(이미 정했으면 조용히 지나감).
        if SellWatch.isWatched(target) || SellWatch.isReentryWatched(target) {
            Task { await SellWatch.requestPermission() }
        }
        return target
    }

    private func save() {
        persist()
        dismiss()
    }

    private func deleteAsset() {
        if let asset { context.delete(asset) }
        context.saveReporting(String(localized: "자산"))
        dismiss()
    }
}

// 금액을 좌우 스와이프(드래그)로 조절하는 컨트롤 — 타이핑 없이 선택한 단위만큼
// 증감한다. 밀 때마다 값이 단위 배수로 스냅되어 5,000만 → 2,500만 같은 굵직한
// 변경이 몇 번의 스와이프로 끝난다.
struct AmountScrubber: View {
    @Binding var value: String   // 콤마 없는 숫자 문자열 (예: "50000000")

    private static let units: [(label: String, step: Double)] = [
        (String(localized: "1만"), 10_000), (String(localized: "10만"), 100_000), (String(localized: "100만"), 1_000_000), (String(localized: "1000만"), 10_000_000)
    ]
    // 사용자가 단위를 고르기 전엔 값 크기에 맞는 단위를 자동 선택.
    @State private var unitIndex: Int?
    // 룰러 상태 — 눈금의 시각적 오프셋과 드래그 증분·스텝 누적.
    @State private var phase: CGFloat = 0
    @State private var lastDragX: CGFloat = 0
    @State private var stepAccum: CGFloat = 0
    private let tickSpacing: CGFloat = 12

    private var numeric: Double { Double(value) ?? 0 }

    private var autoUnitIndex: Int {
        switch numeric {
        case ..<1_000_000:    return 0   // 100만 미만 → 1만
        case ..<30_000_000:   return 1   // 3천만 미만 → 10만
        case ..<300_000_000:  return 2   // 3억 미만 → 100만
        default:              return 3   // 그 이상 → 1000만
        }
    }
    private var currentUnitIndex: Int { unitIndex ?? autoUnitIndex }
    private var step: Double { Self.units[currentUnitIndex].step }

    var body: some View {
        VStack(spacing: 8) {
            ruler
            HStack(spacing: 6) {
                Text("단위")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecond)
                ForEach(Self.units.indices, id: \.self) { i in
                    let selected = currentUnitIndex == i
                    Button { unitIndex = i } label: {
                        Text(Self.units[i].label)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(selected ? Theme.accent.opacity(0.2) : Theme.surfaceHigh)
                            .foregroundStyle(selected ? Theme.accentText : Theme.textPrimary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Spacer()
            }
        }
        .padding(.vertical, 2)
        .tapFeedback(.selection, trigger: value)
    }

    // 측정 테이프처럼 눈금이 손가락을 따라 흐르는 룰러 — 가운데 포인터가 기준점.
    // 오른쪽으로 밀면 증가, 왼쪽으로 밀면 감소. 눈금 한 칸에 한 단위씩, 칸마다 햅틱.
    private var ruler: some View {
        ZStack {
            Canvas { ctx, size in
                let mid = size.width / 2
                // 굵은 눈금(5칸 주기)이 이어져 보이도록 주기 단위로 오프셋을 순환.
                let period = tickSpacing * 5
                let shift = phase.truncatingRemainder(dividingBy: period)
                let count = Int(size.width / tickSpacing) + 12
                for k in (-count / 2)...(count / 2) {
                    let x = mid + CGFloat(k) * tickSpacing + shift
                    guard x >= 4, x <= size.width - 4 else { continue }
                    let isMajor = k % 5 == 0
                    let h: CGFloat = isMajor ? 18 : 10
                    var line = Path()
                    line.move(to: CGPoint(x: x, y: (size.height - h) / 2))
                    line.addLine(to: CGPoint(x: x, y: (size.height + h) / 2))
                    // 가장자리로 갈수록 옅게 — 테이프가 계속 이어지는 느낌.
                    let edge = min(x, size.width - x) / (size.width / 2)
                    let alpha = 0.18 + 0.55 * Double(min(1, edge * 2.2))
                    ctx.stroke(line, with: .color(Theme.textSecond.opacity(alpha)),
                               lineWidth: isMajor ? 1.6 : 1)
                }
            }
            // 중앙 포인터 — 현재 값의 기준선.
            Capsule()
                .fill(Theme.accent)
                .frame(width: 3, height: 26)
                .shadow(color: Theme.accent.opacity(0.5), radius: 3)
            // 방향 힌트.
            HStack {
                Image(systemName: "chevron.compact.left")
                Spacer()
                Image(systemName: "chevron.compact.right")
            }
            .font(.footnote)
            .foregroundStyle(Theme.textSecond.opacity(0.6))
            .padding(.horizontal, 8)
        }
        .frame(height: 46)
        .background(Theme.surfaceHigh)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        // 줄자처럼 오른쪽으로 밀면 커진다. 아랍어에서도 눈금과 손가락 방향이 같도록 고정한다.
        .dataAxisLeftToRight()
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { g in
                    let delta = g.translation.width - lastDragX
                    lastDragX = g.translation.width
                    phase += delta
                    stepAccum += delta
                    while stepAccum >= tickSpacing { stepAccum -= tickSpacing; apply(deltaSteps: 1) }
                    while stepAccum <= -tickSpacing { stepAccum += tickSpacing; apply(deltaSteps: -1) }
                }
                .onEnded { _ in
                    lastDragX = 0
                    stepAccum = 0
                    // 눈금을 가장 가까운 칸에 스냅해 '딱' 멈춘 느낌으로.
                    withAnimation(.snappy(duration: 0.18)) {
                        phase = (phase / tickSpacing).rounded() * tickSpacing
                    }
                }
        )
        // VoiceOver 는 위아래로 쓸어 한 단위씩 조절한다.
        .accessibilityElement()
        .accessibilityLabel("금액 조절")
        .accessibilityValue("\(Fmt.krw(numeric))원")
        .accessibilityHint("단위: \(Self.units[currentUnitIndex].label)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: apply(deltaSteps: 1)
            case .decrement: apply(deltaSteps: -1)
            @unknown default: break
            }
        }
    }

    // 현재 값을 단위 배수로 스냅한 뒤 스텝만큼 증감. 0 아래로는 내려가지 않는다.
    private func apply(deltaSteps: Int) {
        let snapped = (numeric / step).rounded() * step
        let next = max(0, snapped + Double(deltaSteps) * step)
        value = next > 0 ? String(Int(next.rounded())) : ""
    }
}

// A candidate holding read from a screenshot — editable before import.
struct ParsedHolding: Identifiable {
    let id = UUID()
    var name: String
    var amountText: String   // raw digits, shown comma-grouped
    // 손익(원)과 수익률(%) — 화면에 있으면 투자 원금(평가액 − 손익)을 채운다.
    var gain: Double? = nil
    var gainPct: Double? = nil
    // 이름이 '…'로 잘렸다 — 기존 종목과는 앞부분으로 맞추고, 새로 넣을 땐 고쳐 달라고 한다.
    var truncated = false
    // 평가액이 가려져 손익·수익률로 거꾸로 계산했다.
    var estimated = false
    var include: Bool = true
    // 표·증권사에서 온 줄은 종목코드·수량·매입금액을 안다 — 이름으로 찾거나 평가액으로 거꾸로 셈하지 않는다.
    var symbol = ""
    var isUS = false
    var quantity: Double? = nil
    var cost: Double? = nil
    // 금액이 달러다 — 화면에 내기 전에 원으로 바꾼다(HoldingsFile.toKRW).
    var inUSD = false

    var amount: Double { Double(amountText) ?? 0 }
}

// On-device OCR of a holdings screenshot → candidate rows. Uses Vision (no
// network, nothing leaves the device). Heuristic parsing, so the UI always lets
// the user correct/deselect before anything is saved.
//
// 두 가지 배치를 읽는다.
//  · 두 줄 배치(뱅크샐러드·토스 등) — 왼쪽 종목명, 오른쪽 위 평가액 "23,157,790원",
//    그 아래 손익 "▲ 2,363,961원(11.36%)". 화살표는 OCR이 엉뚱한 글자로 읽으므로
//    손익의 부호는 괄호 속 수익률에서, 없으면 앞의 +/− 에서 가져온다.
//    토스 증권 탭은 손익에 '원'이 없고("+2,938,713 (11.4%)") 종목명 아래에 "61주" 가 있다 —
//    그 수량과 티커(AAPL)를 함께 넘겨, 기존 종목은 코드로 맞추고 수량까지 갱신한다.
//  · 한 줄 배치 — 종목명과 금액이 한 줄에. 두 줄 배치로 하나도 못 읽었을 때만.
enum HoldingsOCR {
    private typealias Token = (text: String, box: CGRect)

    private static let numberRegex = try! NSRegularExpression(pattern: #"[0-9][0-9,]*(?:\.[0-9]+)?"#)
    private static let valueRegex = try! NSRegularExpression(pattern: #"^\s*([0-9][0-9,]*)\s*원\s*$"#)
    private static let changeRegex = try! NSRegularExpression(
        pattern: #"([+\-−]?)\s*([0-9][0-9,]*)\s*원?\s*\(\s*([+\-−]?[0-9]+(?:\.[0-9]+)?)\s*%\s*\)"#)
    // 영문 대문자로만 된 국내 종목 이름 — 미국 티커와 모양이 같다.
    private static let koreanLatinNames: Set<String> = ["NAVER", "LG", "SK", "KT", "GS", "CJ", "LS", "HD",
                                                        "SBS", "KCC", "OCI", "BGF", "DL", "HL", "SKC", "KG"]
    // 종목명 아래의 보유 수량 "61주" · "20.364378주".
    private static let quantityRegex = try! NSRegularExpression(pattern: #"^\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s*주\s*$"#)
    // 종목명 자리에 걸리는 화면 글자들.
    private static let notNames: Set<String> = ["자산", "조회", "목표", "홈", "가계부", "건강보험",
                                                "금융쇼핑", "투자", "주식", "전체", "국내", "해외"]

    static func rows(from cg: CGImage) -> [ParsedHolding] {
        var tokens: [Token] = []
        let request = VNRecognizeTextRequest { req, _ in
            for o in (req.results as? [VNRecognizedTextObservation]) ?? [] {
                if let s = o.topCandidates(1).first?.string { tokens.append((s, o.boundingBox)) }
            }
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["ko-KR", "en-US"]
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        try? handler.perform([request])
        let paired = parsePaired(tokens)
        return paired.isEmpty ? parseSingleLine(tokens) : paired
    }

    /// 여러 장에서 읽은 줄을 합친다. 스크롤 캡처가 겹치면 같은 종목이 두 번 나오므로
    /// 이름과 평가액이 같은 줄은 하나만 남긴다.
    static func merge(_ batches: [[ParsedHolding]]) -> [ParsedHolding] {
        var out: [ParsedHolding] = []
        for row in batches.joined() {
            if let i = out.firstIndex(where: {
                normalized($0.name) == normalized(row.name) && abs($0.amount - row.amount) < 1
            }) {
                // 화면 끝에 걸려 손익·수량이 잘린 쪽보다 다 보인 쪽을 남긴다.
                let info = { (r: ParsedHolding) in (r.gain != nil ? 1 : 0) + (r.quantity != nil ? 1 : 0) }
                if info(row) > info(out[i]) { out[i] = row }
            } else {
                out.append(row)
            }
        }
        return out
    }

    /// 이름 비교용 — 띄어쓰기·말줄임·대소문자를 지운다.
    static func normalized(_ s: String) -> String {
        s.lowercased().filter { !$0.isWhitespace && $0 != "." && $0 != "…" }
    }

    private static func match(_ re: NSRegularExpression, _ s: String) -> [String]? {
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (1..<m.numberOfRanges).map { ns.substring(with: m.range(at: $0)) }
    }

    private static func number(_ s: String) -> Double? {
        Double(s.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "−", with: "-"))
    }

    // boundingBox origin is bottom-left, so a larger midY is higher up.
    private static func parsePaired(_ tokens: [Token]) -> [ParsedHolding] {
        let values = tokens.filter { $0.box.midX > 0.5 && match(valueRegex, $0.text) != nil }
        let changes = tokens.filter { match(changeRegex, $0.text) != nil }
        let quantities = tokens.filter { $0.box.midX < 0.55 && match(quantityRegex, $0.text) != nil }
        let names = tokens.filter { t in
            let text = t.text.trimmingCharacters(in: .whitespaces)
            // 티커 O 는 OCR 이 숫자 0 으로 읽는다.
            let isTickerO = text == "0" || text == "O"
            return t.box.minX < 0.45 && t.box.midX < 0.55
                && (t.text.rangeOfCharacter(from: .letters) != nil || isTickerO)
                && match(valueRegex, t.text) == nil && match(changeRegex, t.text) == nil
                && match(quantityRegex, t.text) == nil
                && !notNames.contains(text)
                && t.text.range(of: #"^\d{1,2}:\d{2}"#, options: .regularExpression) == nil
        }
        var out: [ParsedHolding] = []
        for v in values.sorted(by: { $0.box.midY > $1.box.midY }) {
            let lineH = v.box.height
            // 평가액 바로 아래 줄의 손익.
            let change = changes
                .filter { $0.box.midY < v.box.midY && v.box.midY - $0.box.midY < lineH * 2 }
                .max { $0.box.midY < $1.box.midY }
            let rowMid = change.map { (v.box.midY + $0.box.midY) / 2 } ?? v.box.midY
            let inRow = { (t: Token) in abs(t.box.midY - rowMid) < lineH * 1.6 }
            // 종목명은 평가액과 같은 윗줄에 있다. 아이콘 속 글자(코카콜라 로고 · "S&P")는
            // 작아서 거른다 — 그것밖에 없을 때만 쓴다.
            let rowNames = names.filter(inRow)
            let sized = rowNames.filter { $0.box.height >= lineH * 0.55 }
            guard let name = (sized.isEmpty ? rowNames : sized)
                .min(by: { abs($0.box.midY - v.box.midY) < abs($1.box.midY - v.box.midY) })
            else { continue }

            var value = match(valueRegex, v.text).flatMap { number($0[0]) } ?? 0
            var gain: Double?
            var pct: Double?
            var estimated = false
            if let c = change, let g = match(changeRegex, c.text),
               let amt = number(g[1]), let p = number(g[2]) {
                let negative = p < 0 || g[0] == "-" || g[0] == "−"
                pct = negative ? -abs(p) : p
                gain = negative ? -amt : amt
                // 버튼에 가려 평가액 앞자리가 잘리면 손익·수익률과 맞지 않는다 — 거꾸로 계산한다.
                if p != 0, abs(p) < 100 || !negative {
                    let cost = amt / abs(p / 100)
                    let implied = cost + (gain ?? 0)
                    if implied > 0, value == 0 || abs(implied - value) / implied > 0.05 {
                        value = implied.rounded()
                        estimated = true
                    }
                }
            }
            guard value > 0 else { continue }
            var raw = name.text.trimmingCharacters(in: .whitespaces)
            if raw == "0" { raw = "O" }
            // 말줄임이 OCR에서 빠지기도 한다 — 이름 칸 끝까지 찬 이름도 잘린 것으로 본다.
            // 가려져 평가액을 계산한 줄은 이름도 가려졌을 수 있다.
            let truncated = raw.hasSuffix("…") || raw.hasSuffix("...") || raw.hasSuffix("..")
                || name.box.maxX >= 0.47 || estimated
            let clean = raw.trimmingCharacters(in: CharacterSet(charactersIn: ".… "))
            var row = ParsedHolding(name: clean, amountText: String(Int(value)),
                                    gain: gain, gainPct: pct,
                                    truncated: truncated, estimated: estimated)
            // 보유 수량 — 종목명 아래 "61주".
            if let q = quantities.filter(inRow)
                .min(by: { abs($0.box.midY - rowMid) < abs($1.box.midY - rowMid) }),
               let n = match(quantityRegex, q.text).flatMap({ number($0[0]) }), n > 0 {
                row.quantity = n
            }
            // 티커(AAPL · BRK.A)면 코드로 기존 종목과 맞춘다. 금액은 화면대로 원이다.
            // 영문 대문자 이름의 국내 종목(NAVER · LG …)은 티커로 보지 않고 이름으로 맞춘다.
            if !truncated, !koreanLatinNames.contains(clean), let sym = HoldingsFile.symbol(clean) {
                row.symbol = sym.code
                row.isUS = sym.isUS
                row.inUSD = false
            }
            out.append(row)
        }
        return out
    }

    // Group tokens that sit on the same visual line, then parse each line.
    private static func parseSingleLine(_ tokens: [Token]) -> [ParsedHolding] {
        guard !tokens.isEmpty else { return [] }
        let sorted = tokens.sorted { $0.box.midY > $1.box.midY }
        var lines: [[Token]] = []
        let rowGap: CGFloat = 0.015
        for t in sorted {
            if let ref = lines.last?.first, abs(ref.box.midY - t.box.midY) < rowGap {
                lines[lines.count - 1].append(t)
            } else {
                lines.append([t])
            }
        }
        return lines.compactMap { line in
            let text = line.sorted { $0.box.minX < $1.box.minX }
                .map(\.text).joined(separator: " ")
            return parseLine(text)
        }
    }

    private static func parseLine(_ line: String) -> ParsedHolding? {
        let ns = line as NSString
        let full = NSRange(location: 0, length: ns.length)
        let matches = numberRegex.matches(in: line, range: full)
        let numbers = matches.compactMap { m -> Double? in
            Double(ns.substring(with: m.range).replacingOccurrences(of: ",", with: ""))
        }
        // 평가액 ≈ the largest sizeable number on the line; small numbers are
        // share counts / percentages and are ignored.
        guard let amount = numbers.filter({ $0 >= 1000 }).max() else { return nil }

        // Name = the line with numbers and trailing symbols stripped out.
        var name = numberRegex.stringByReplacingMatches(in: line, range: full, withTemplate: " ")
        let junk = CharacterSet(charactersIn: "원%+-▲▼△▽()[]{}·,.\\/|").union(.decimalDigits)
        name = name.components(separatedBy: junk).joined(separator: " ")
        name = name.split(separator: " ").joined(separator: " ").trimmingCharacters(in: .whitespaces)
        // Require a real name (some letters, not just a stray number row).
        guard name.count >= 2, name.rangeOfCharacter(from: .letters) != nil else { return nil }

        return ParsedHolding(name: name, amountText: String(Int(amount)))
    }
}

// 캡처를 여러 장 고르면 읽어서 — 이미 있는 종목은 평가액·원금을 갱신하고,
// 없는 종목만 새로 넣는다. 캡처에 안 보인 기존 종목은 '판 종목'으로 고를 수 있다.
struct ScreenshotImportView: View {
    let startingSortOrder: Int

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Asset.sortOrder) private var assets: [Asset]
    @Query private var settingsList: [FireSettings]

    // 줄마다 이름으로 찾은 종목코드 후보와 고른 것. chosen 이 nil 이면 코드 없이(수동 평가액) 넣는다.
    struct SymbolLookup {
        var candidates: [PriceService.SymbolCandidate] = []
        var chosen: PriceService.SymbolCandidate?
        var ambiguous = false
        var loading = true
    }
    @State private var lookups: [UUID: SymbolLookup] = [:]
    // 적용 중 — 코드를 붙인 종목의 시세를 받아 수량을 맞춘다. (n/전체)
    @State private var applyProgress: (done: Int, total: Int)?

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var rows: [ParsedHolding] = []
    @State private var processing = false
    @State private var didProcess = false
    @State private var loadError: String?
    @State private var imageCount = 0
    @State private var showingFile = false
    @State private var showingKIS = false
    // 캡처에 없던 기존 종목 중 '팔았다'고 고른 것.
    @State private var soldKeys: Set<UUID> = []
    // 사람이 직접 고른 매핑 — 줄 → 기존 종목, 또는 '새 종목'으로 못 박은 줄. 자동 매칭보다 먼저.
    @State private var manualMatch: [UUID: UUID] = [:]
    @State private var forcedNew: Set<UUID> = []

    // 맞춰 볼 기존 종목 — 주식·펀드·코인.
    private var holdings: [Asset] {
        assets.filter { $0.assetClass == .stocks || $0.assetClass == .fund || $0.assetClass == .crypto }
    }

    /// 줄마다 맞는 기존 종목. 사람이 고른 매핑이 먼저이고, 나머지는 이름 앞부분이 같고
    /// (잘린 이름 대비), 같은 이름이 여럿이면 평가액이 가장 가까운 것. 한 종목은 한 줄에만 붙는다.
    private var matches: [UUID: Asset] {
        var out: [UUID: Asset] = [:]
        var used: Set<UUID> = []
        for row in rows where row.include {
            if let key = manualMatch[row.id], let a = holdings.first(where: { $0.key == key }) {
                out[row.id] = a
                used.insert(a.key)
            }
        }
        // 종목코드를 아는 줄은 같은 코드의 종목에 붙인다.
        for row in rows where row.include && !row.symbol.isEmpty && out[row.id] == nil && !forcedNew.contains(row.id) {
            let code = PriceService.krCode(row.symbol)
            if let a = holdings.first(where: { !used.contains($0.key) && PriceService.krCode($0.symbol) == code }) {
                out[row.id] = a
                used.insert(a.key)
            }
        }
        for row in rows where row.include && out[row.id] == nil && !forcedNew.contains(row.id) {
            let stem = HoldingsOCR.normalized(row.name)
            guard stem.count >= 2 else { continue }
            let pick = holdings
                .filter { a in
                    let n = HoldingsOCR.normalized(a.name)
                    return !used.contains(a.key) && !n.isEmpty && (n.hasPrefix(stem) || stem.hasPrefix(n))
                }
                .min { abs($0.amount - row.amount) < abs($1.amount - row.amount) }
            if let pick {
                out[row.id] = pick
                used.insert(pick.key)
            }
        }
        return out
    }

    private var missing: [Asset] {
        let matched = Set(matches.values.map(\.key))
        return holdings.filter { !matched.contains($0.key) }
    }

    private var selected: [ParsedHolding] { rows.filter { $0.include && $0.amount > 0 } }

    private var applyLabel: String {
        let m = matches
        let upd = selected.filter { m[$0.id] != nil }.count
        let add = selected.count - upd
        var parts: [String] = []
        if upd > 0 { parts.append(String(localized: "갱신 \(upd)")) }
        if add > 0 { parts.append(String(localized: "추가 \(add)")) }
        if !soldKeys.isEmpty { parts.append(String(localized: "정리 \(soldKeys.count)")) }
        return parts.isEmpty ? String(localized: "적용") : parts.joined(separator: " · ")
    }

    var body: some View {
        NavigationStack {
            Group {
                if let p = applyProgress {
                    VStack(spacing: 14) {
                        ProgressView(value: Double(p.done), total: Double(max(p.total, 1))).tint(Theme.accent)
                        Text("시세를 확인해 수량을 맞추는 중… \(p.done)/\(p.total)")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecond)
                    }
                    .padding(40)
                } else if processing {
                    VStack(spacing: 14) {
                        ProgressView().tint(Theme.accent)
                        Text("이미지에서 종목을 읽는 중…")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecond)
                    }
                } else if didProcess {
                    reviewContent
                } else {
                    intro
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("가져오기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소", systemImage: "xmark") { dismiss() } }
                if didProcess, !rows.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(applyLabel, systemImage: "checkmark") { Task { await apply() } }
                            .disabled((selected.isEmpty && soldKeys.isEmpty) || applyProgress != nil)
                    }
                }
            }
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await process(items) }
        }
        .fileImporter(isPresented: $showingFile, allowedContentTypes: Self.tableTypes) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            Task { await ingestTable((try? Data(contentsOf: url)).flatMap(HoldingsFile.text)) }
        }
        .sheet(isPresented: $showingKIS) {
            KISImportSheet { new in Task { await ingest(new) } }
        }
    }

    // 증권사가 내주는 표 — CSV·TSV·글자, 그리고 'HTML 로 된 .xls'.
    private static let tableTypes: [UTType] = [.commaSeparatedText, .tabSeparatedText, .plainText, .html]
        + [UTType(filenameExtension: "xls")].compactMap { $0 }

    /// 캡처 말고 가져오는 길 — 표 파일, 복사한 표 붙여넣기, 한국투자증권.
    private var otherSources: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button { showingFile = true } label: {
                    Label("CSV 파일", systemImage: "doc.text").frame(maxWidth: .infinity)
                }
                PasteButton(payloadType: String.self) { texts in
                    Task { await ingestTable(texts.first) }
                }
                .labelStyle(.titleAndIcon)
            }
            Button { showingKIS = true } label: {
                Label("한국투자증권에서 불러오기", systemImage: "building.columns").frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .tint(Theme.accentText)
        .buttonBorderShape(.capsule)
        .font(.subheadline.weight(.semibold))
    }

    private func ingestTable(_ text: String?) async {
        let new = text.map(HoldingsFile.rows) ?? []
        guard !new.isEmpty else {
            loadError = String(localized: "표에서 종목을 찾지 못했어요. 종목코드(또는 종목명)·수량·평균단가 칸이 있는지 확인해 주세요. 엑셀 파일이면 CSV로 저장해서 골라 주세요.")
            return
        }
        await ingest(new)
    }

    /// 어느 길로 왔든 같은 검토 화면으로 — 달러는 원으로 바꾸고, 이미 읽은 줄 뒤에 붙인다.
    private func ingest(_ new: [ParsedHolding]) async {
        loadError = nil
        rows = HoldingsOCR.merge([rows, await HoldingsFile.toKRW(new)])
        didProcess = true
        await lookup(rows)
    }

    private var picker: some View {
        PhotosPicker(selection: $pickerItems, maxSelectionCount: 10, matching: .screenshots) {
            HStack {
                Image(systemName: "photo.on.rectangle")
                Text(didProcess ? "캡처 더 고르기" : "캡처 고르기 (여러 장)")
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(Theme.accent)
            .foregroundStyle(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private var intro: some View {
        VStack(spacing: 22) {
            Image(systemName: "text.viewfinder")
                .font(.system(.largeTitle))
                .foregroundStyle(Theme.accentText)
            VStack(spacing: 8) {
                Text("보유 종목을 가져오세요")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                Text("증권사 앱 캡처, 증권사에서 내려받은 CSV나 복사한 표, 한국투자증권 계좌 중 편한 길로 가져오세요. 이미 있는 종목은 갱신하고 없는 것만 더해요. 캡처와 표는 기기에서만 읽고, 종목코드를 찾을 때 종목 이름만 네이버 증권에 물어봐요.")
                    .multilineTextAlignment(.center)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecond)
            }
            picker
            otherSources
            if let loadError {
                Text(loadError)
                    .font(.caption)
                    .foregroundStyle(Theme.negative)
            }
        }
        .padding(28)
    }

    @ViewBuilder
    private var reviewContent: some View {
        if rows.isEmpty {
            VStack(spacing: 18) {
                Image(systemName: "questionmark.viewfinder")
                    .font(.system(.largeTitle))
                    .foregroundStyle(Theme.textSecond)
                Text("종목을 읽지 못했어요")
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                Text("종목명과 금액이 잘 보이는 캡처로 다시 시도해 보세요.")
                    .multilineTextAlignment(.center)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecond)
                picker
            }
            .padding(28)
        } else {
            let m = matches
            List {
                Section {
                    ForEach($rows) { $row in
                        rowView($row, match: m[row.id])
                            .listRowBackground(Theme.surface)
                    }
                } header: {
                    if imageCount > 0 {
                        Text("캡처 \(imageCount)장에서 \(rows.count)개 읽음 · 잘못된 건 끄거나 고치세요")
                    } else {
                        Text("\(rows.count)개 읽음 · 잘못된 건 끄거나 고치세요")
                    }
                } footer: {
                    Text("갱신은 평가액과 투자 원금(평가액 − 손익)을 바꿔요. 종목코드를 찾은 종목은 시세를 받아 수량을 평가액에 맞추고, 시세 자동과 매도 알림(고점 대비 10%)이 켜져요. 코드를 못 찾으면 평가액만 수동값으로 들어가요.")
                        .font(.caption)
                }

                if !missing.isEmpty {
                    Section {
                        ForEach(missing) { a in
                            Button {
                                if soldKeys.contains(a.key) { soldKeys.remove(a.key) } else { soldKeys.insert(a.key) }
                            } label: {
                                HStack {
                                    Image(systemName: soldKeys.contains(a.key) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(soldKeys.contains(a.key) ? Theme.negative : Theme.textSecond)
                                    Text(a.name).foregroundStyle(Theme.textPrimary)
                                    Spacer()
                                    Text("\(Fmt.krw(a.amount))원")
                                        .font(.system(.footnote, design: .rounded))
                                        .foregroundStyle(Theme.textSecond)
                                }
                            }
                            .listRowBackground(Theme.surface)
                            .accessibilityAddTraits(soldKeys.contains(a.key) ? .isSelected : [])
                        }
                    } header: {
                        Text("가져온 목록에 없는 기존 종목 \(missing.count)개")
                    } footer: {
                        Text("판 종목만 골라 주세요 — 고른 것은 자산에서 지워요. 다른 계좌에 있거나 덜 가져와서 빠진 거라면 그대로 두면 됩니다.")
                            .font(.caption)
                    }
                }

                Section {
                    VStack(spacing: 10) {
                        picker
                        otherSources
                        if let loadError {
                            Text(loadError)
                                .font(.caption)
                                .foregroundStyle(Theme.negative)
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .keyboardDismissable()
        }
    }

    private func rowView(_ row: Binding<ParsedHolding>, match: Asset?) -> some View {
        let r = row.wrappedValue
        return HStack(alignment: .top, spacing: 10) {
            Button { row.wrappedValue.include.toggle() } label: {
                Image(systemName: r.include ? "checkmark.circle.fill" : "circle")
                    .font(.system(.title2))
                    .foregroundStyle(r.include ? Theme.accentText : Theme.textSecond)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(r.name.isEmpty ? String(localized: "가져오기에 포함") : r.name)
            .accessibilityAddTraits(r.include ? .isSelected : [])
            VStack(alignment: .leading, spacing: 6) {
                TextField("종목명", text: row.name)
                    .font(.subheadline.weight(.semibold))
                    .submitLabel(.search)
                    .onSubmit { Task { await lookup([row.wrappedValue], force: true) } }
                HStack(spacing: 6) {
                    // 입력칸이 줄 끝까지 늘어나면 '원' 이 금액과 멀어지므로 숫자 폭에 맞춘다.
                    TextField("평가액", text: row.amountText.commaGrouped)
                        .keyboardType(.numberPad)
                        .font(.system(.subheadline, design: .rounded))
                        .fixedSize()
                    Text("원").foregroundStyle(Theme.textSecond)
                    Spacer(minLength: 0)
                }
                if let q = r.quantity {
                    // 자산 목록의 보유 수량 줄과 같은 문구.
                    let unit = String(localized: "shares.unit", defaultValue: "주")
                    let avg = (r.cost ?? 0) / q
                    Text(avg > 0
                         ? "\(Fmt.number(q))\(unit) · 평단 \(Fmt.krw(avg))원"
                         : "\(Fmt.number(q))\(unit)")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecond)
                }
                if let g = r.gain, let p = r.gainPct {
                    Text("손익 \(g >= 0 ? "+" : "−")\(Fmt.krw(abs(g)))원 (\(Fmt.trimNumber(p))%)")
                        .font(.caption)
                        .foregroundStyle(g >= 0 ? Theme.positive : Theme.negative)
                }
                // 무엇을 할지 — 기존 종목 갱신인지, 새 종목인지. 눌러서 직접 맞출 수 있다.
                matchMenu(r, match: match)
                if needsSymbol(r, match: match) { symbolLine(r) }
                if r.estimated {
                    Label("평가액이 가려져 손익·수익률로 계산했어요. 확인해 주세요.", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(Theme.accentText)
                }
                if r.truncated && match == nil && lookups[r.id]?.chosen == nil {
                    Label("이름이 잘렸어요. 전체 이름으로 고쳐 주세요.", systemImage: "pencil")
                        .font(.caption)
                        .foregroundStyle(Theme.accentText)
                }
            }
            .opacity(r.include ? 1 : 0.4)
        }
    }

    /// 이 줄을 어느 기존 종목에 맞출지(또는 새 종목으로 넣을지) 사람이 고르는 메뉴.
    private func matchMenu(_ r: ParsedHolding, match: Asset?) -> some View {
        Menu {
            Button("새 종목으로 추가") { setMatch(r, to: nil) }
            Section("기존 종목 갱신") {
                ForEach(holdings) { a in
                    Button {
                        setMatch(r, to: a)
                    } label: {
                        if match?.key == a.key {
                            Label("\(a.name) · \(Fmt.krw(a.amount))원", systemImage: "checkmark")
                        } else {
                            Text("\(a.name) · \(Fmt.krw(a.amount))원")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                if let match {
                    Text("‘\(match.name)’ 갱신 · \(Fmt.krw(match.amount)) → \(Fmt.krw(r.amount))원")
                        .foregroundStyle(Theme.textSecond)
                } else {
                    Text("새 종목으로 추가")
                        .foregroundStyle(Theme.accentText)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecond)
            }
            .font(.caption)
            .multilineTextAlignment(.leading)
        }
    }

    /// 매핑을 바꾼다. 한 종목은 한 줄에만 — 다른 줄이 그 종목을 잡고 있었으면 풀어 준다.
    private func setMatch(_ r: ParsedHolding, to asset: Asset?) {
        if let asset {
            for (id, key) in manualMatch where key == asset.key { manualMatch[id] = nil }
            manualMatch[r.id] = asset.key
            forcedNew.remove(r.id)
        } else {
            manualMatch[r.id] = nil
            forcedNew.insert(r.id)
        }
        // 새 종목이 됐거나 코드 없는 종목에 붙었으면 종목코드를 찾아 둔다.
        Task { await lookup([r]) }
    }

    private func process(_ items: [PhotosPickerItem]) async {
        processing = true
        loadError = nil
        defer {
            processing = false
            pickerItems = []
        }
        var images: [CGImage] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self),
               let source = CGImageSourceCreateWithData(data as CFData, nil),
               let img = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                images.append(img)
            }
        }
        guard !images.isEmpty else {
            loadError = String(localized: "이미지를 불러오지 못했습니다.")
            return
        }
        let batches = await Task.detached(priority: .userInitiated) {
            images.map { HoldingsOCR.rows(from: $0) }
        }.value
        // 이미 읽어 둔 줄 뒤에 이어 붙인다 — 캡처를 나눠 골라도 된다.
        rows = HoldingsOCR.merge([rows] + batches)
        imageCount += images.count
        didProcess = true
        await lookup(rows)
    }

    // 코드가 필요한 줄 — 새 종목이거나, 맞춘 기존 종목에 코드가 아직 없을 때.
    private func needsSymbol(_ r: ParsedHolding, match: Asset?) -> Bool {
        guard let match else { return true }
        return match.symbol.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// 이름으로 종목코드를 찾는다(한꺼번에). 이미 찾은 줄은 건너뛴다(force 면 다시).
    private func lookup(_ targets: [ParsedHolding], force: Bool = false) async {
        let m = matches
        let todo = targets.filter { needsSymbol($0, match: m[$0.id]) && (force || lookups[$0.id] == nil) }
        for r in todo { lookups[r.id] = SymbolLookup() }
        await withTaskGroup(of: (UUID, SymbolLookup).self) { group in
            for r in todo {
                let name = r.name
                let value = r.amount
                let truncated = r.truncated
                let symbol = r.symbol
                let isUS = r.isUS
                group.addTask {
                    // 코드를 아는 줄 — 그 코드 그대로. 이름이 없으면 코드로 찾아 이름만 채운다.
                    if !symbol.isEmpty {
                        let known = PriceService.SymbolCandidate(code: symbol, name: name.isEmpty ? symbol : name,
                                                                 market: isUS ? "US" : "KRX", isUS: isUS)
                        var pick = known
                        if name.isEmpty, let hit = await PriceService.searchSymbols(symbol).first(where: {
                            PriceService.krCode($0.code) == PriceService.krCode(symbol) && $0.isUS == isUS
                        }) { pick = hit }
                        return (r.id, SymbolLookup(candidates: [pick], chosen: pick, loading: false))
                    }
                    let cands = await PriceService.searchSymbols(name)
                    var best = PriceService.bestSymbol(for: name, in: cands, truncated: truncated)
                    if best.ambiguous, let byShares = await Self.pickByWholeShares(name: name, value: value, in: cands) {
                        best = (byShares, false)
                    }
                    return (r.id, SymbolLookup(candidates: Array(cands.prefix(8)), chosen: best.pick,
                                               ambiguous: best.ambiguous, loading: false))
                }
            }
            for await (id, result) in group { lookups[id] = result }
        }
    }

    /// 잘린 이름으로 국내 후보가 여럿일 때 — 국내 주식은 1주 단위로 사므로, 평가액 ÷ 지금 가격이
    /// 딱 떨어지는 후보가 하나뿐이면 그게 내 종목이다. 캡처가 오늘 것일수록 잘 맞는다.
    private static func pickByWholeShares(name: String, value: Double,
                                          in cands: [PriceService.SymbolCandidate]) async -> PriceService.SymbolCandidate? {
        let q = HoldingsOCR.normalized(name)
        let pool = cands.filter { !$0.isUS && HoldingsOCR.normalized($0.name).hasPrefix(q) }.prefix(6)
        guard pool.count > 1, value > 0 else { return nil }
        var hits: [PriceService.SymbolCandidate] = []
        for c in pool {
            guard let price = await PriceService.naverKRPrice(code: c.code), price > 0 else { continue }
            let shares = value / price
            // 소수부가 0.01주 안쪽이어야 '딱 떨어진다'. 캡처 뒤 값이 움직였으면 아무것도 안 맞고 사람이 고른다.
            if shares >= 1, abs(shares - shares.rounded()) < 0.01 { hits.append(c) }
        }
        return hits.count == 1 ? hits[0] : nil
    }

    @ViewBuilder
    private func symbolLine(_ r: ParsedHolding) -> some View {
        if let l = lookups[r.id] {
            if l.loading {
                Text("종목코드 찾는 중…")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecond)
            } else if l.candidates.isEmpty {
                Label("종목코드를 못 찾았어요. 이름을 고치고 ‘검색’을 눌러 보세요.", systemImage: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecond)
            } else {
                Menu {
                    ForEach(l.candidates) { c in
                        Button("\(c.name) · \(c.code) (\(c.market))") {
                            lookups[r.id]?.chosen = c
                            lookups[r.id]?.ambiguous = false
                        }
                    }
                    Button("코드 없이 넣기 (수동 평가액)", role: .destructive) {
                        lookups[r.id]?.chosen = nil
                        lookups[r.id]?.ambiguous = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: l.chosen == nil ? "minus.circle" : "checkmark.seal.fill")
                        Text(l.chosen.map { "\($0.code) · \($0.name)" } ?? "코드 없이 넣기")
                            .fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(l.chosen == nil ? Theme.textSecond : Theme.positive)
                }
                if l.ambiguous {
                    Label("비슷한 종목이 \(l.candidates.count)개예요. 맞는지 눌러서 확인해 주세요.",
                          systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(Theme.accentText)
                }
            }
        }
    }

    private static let etfBrands = ["TIGER", "KODEX", "SOL", "ACE", "RISE", "KBSTAR", "ARIRANG",
                                    "HANARO", "PLUS", "KOSEF", "TIMEFOLIO", "WON", "1Q"]

    private func apply() async {
        let m = matches
        let settings = settingsList.first ?? FireSettings()
        var order = startingSortOrder
        let work = selected
        applyProgress = (0, work.count)
        for row in work {
            let value = row.amount
            let cost = row.cost ?? row.gain.map { value - $0 }
            let pick = needsSymbol(row, match: m[row.id]) ? lookups[row.id]?.chosen : nil
            let target: Asset
            if let a = m[row.id] {
                target = a
            } else {
                let name = pick?.name ?? row.name.trimmingCharacters(in: .whitespaces)
                let upper = name.uppercased()
                let isETF = Self.etfBrands.contains { upper.hasPrefix($0 + " ") }
                target = Asset(name: name, assetClass: isETF ? .fund : .stocks,
                               incomeKind: .dividend, liquidity: .liquid, sortOrder: order)
                context.insert(target)
                order += 1
            }
            target.amount = value
            // 매매 원장이 있으면 원금·수량은 원장이 진실 — 건드리지 않는다.
            let ledgerOwned = target.hasTrades
            if !ledgerOwned, let cost, cost > 0 { target.costBasis = cost.rounded() }

            if !ledgerOwned, let q = row.quantity { target.quantity = q }

            // 새로 찾은 코드를 붙이고 시세를 켠다.
            if let pick {
                target.symbol = pick.code
                target.currency = pick.currency
            }
            // 코드가 있으면 지금 시세로 수량을 평가액에 맞춘다 — 그래야 다음 시세 갱신이
            // 평가액을 엉뚱하게 덮어쓰지 않고, 매도 알림도 1주 가격을 안다.
            if !target.symbol.trimmingCharacters(in: .whitespaces).isEmpty,
               pick != nil || target.autoPriced || row.quantity != nil,
               let unit = try? await PriceService.autoValue(
                   assetClass: target.assetClass, symbol: target.symbol, name: target.name,
                   quantity: 1, currency: target.currency, date: Date(),
                   finnhubKey: settings.finnhubKey, kisAppKey: settings.kisAppKey,
                   kisAppSecret: settings.kisAppSecret, dataGoKey: settings.dataGoKey).unit,
               unit > 0 {
                target.autoPriced = true
                target.unitPriceKRW = unit
                target.lastPriced = Date()
                if !ledgerOwned, let q = row.quantity {
                    target.amount = q * unit
                } else if !ledgerOwned {
                    let q = value / unit
                    // 국내 주식은 1주 단위, 미국 주식·코인은 소수점 매수가 있어 넷째 자리까지.
                    target.quantity = target.currency == "KRW" && target.assetClass != .crypto
                        ? max(1, q.rounded()) : (q * 10_000).rounded() / 10_000
                }
                SellWatch.evaluate(target)
            }
            applyProgress = ((applyProgress?.done ?? 0) + 1, work.count)
        }
        for a in holdings where soldKeys.contains(a.key) {
            context.delete(a)
        }
        context.saveReporting(String(localized: "자산"))
        if order > startingSortOrder { AppUsage.log(.assetAdded) }
        applyProgress = nil
        if assets.contains(where: SellWatch.isWatched) { await SellWatch.requestPermission() }
        dismiss()
    }
}

// 돈을 숫자로 입력하면 곧바로 한글 단위(예: "= 3,600만원")로 echo 해서, 자릿수를
// 눈으로 확인할 수 있게 한다. 비었거나 0이면 아무것도 그리지 않는다.
struct MoneyReadout: View {
    let amount: String
    var body: some View {
        let v = Double(amount.filter { $0.isNumber }) ?? 0
        if v > 0 {
            Text("= \(Fmt.krw(v))원")
                .font(.caption)
                .foregroundStyle(Theme.textSecond)
        }
    }
}

// Itemized basis for net worth — shows how each asset/debt contributes so the
// user can see exactly why 순자산 = 총자산(보유 자산 합) − 부채 lands where it does.
struct NetWorthBreakdownView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Asset.sortOrder) private var assets: [Asset]

    private var positives: [Asset] { assets.filter { !$0.isDebt && $0.netValue != 0 } }
    private var debts: [Asset] { assets.filter { $0.isDebt && $0.amount != 0 } }
    private var grossAssets: Double { positives.reduce(0) { $0 + $1.netValue } }
    private var debtTotal: Double { debts.reduce(0) { $0 + $1.amount } }
    private var netWorth: Double { grossAssets - debtTotal }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("순자산").font(.headline)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text("\(Fmt.krw(netWorth))원")
                                .font(.system(.title3, design: .rounded, weight: .bold))
                                .foregroundStyle(netWorth >= 0 ? Theme.accentText : Theme.negative)
                        }
                    }
                    Text("순자산 = 총자산(\(Fmt.krw(grossAssets))원) − 부채(\(Fmt.krw(debtTotal))원)")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecond)
                } footer: {
                    Text("아래에서 자산·부채가 각각 순자산에 얼마씩 더하고 빼는지 확인하세요. 빚을 1,100만 졌는데 순자산이 −600만이라면, 총자산(보유 자산 합)이 500만이라는 뜻이에요.")
                        .font(.caption)
                }

                Section {
                    if positives.isEmpty {
                        Text("등록된 자산이 없어요").font(.caption).foregroundStyle(Theme.textSecond)
                    }
                    ForEach(positives) { a in
                        breakdownRow(a, value: a.netValue, sign: "+", tint: Theme.positive)
                    }
                    subtotal(String(localized: "총자산"), grossAssets, tint: Theme.textPrimary)
                } header: {
                    Text("보유 자산 (+)")
                }

                if !debts.isEmpty {
                    Section {
                        ForEach(debts) { a in
                            breakdownRow(a, value: a.amount, sign: "−", tint: Theme.negative)
                        }
                        subtotal(String(localized: "부채 합계"), debtTotal, sign: "−", tint: Theme.negative)
                    } header: {
                        Text("부채 (−)")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("순자산 내역")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("닫기", systemImage: "xmark") { dismiss() } }
            }
        }
    }

    private func breakdownRow(_ a: Asset, value: Double, sign: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Color(hexCode: a.assetClass.colorHex))
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(a.name.isEmpty ? a.assetClass.label : a.name)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                Text(a.assetClass == .realEstate ? "\(a.assetClass.label) · \(a.realEstateUse.label)" : a.assetClass.label)
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecond)
            }
            Spacer()
            Text("\(sign)\(Fmt.krw(abs(value)))원")
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(tint)
        }
    }

    private func subtotal(_ title: String, _ value: Double, sign: String = "+", tint: Color) -> some View {
        AdaptiveRow {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
        } trailing: {
            Text("\(sign)\(Fmt.krw(value))원")
                .font(.system(.subheadline, design: .rounded).weight(.bold))
                .foregroundStyle(tint)
        }
    }
}

// MARK: - 매도 원칙 한눈에

// 매도 신호의 색 — 익절·목표가(초록) · 손절(빨강) · 준비/근처(주황) · 지켜보는 중(회색).
extension SellWatch.Status {
    var tint: Color {
        switch signal {
        case .stopHit: return exit == .takeProfit ? Theme.positive : Theme.negative
        case .targetHit: return Theme.positive
        case .nearStop, .nearTarget: return .orange
        case .holding: return Theme.textSecond
        }
    }
}

// 상태 칩 — 색은 SellWatch.Status.tint 를 따른다.
struct SellSignalChip: View {
    let status: SellWatch.Status
    var body: some View {
        Text(status.label)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .foregroundStyle(tint)
            .background(tint.opacity(0.14), in: Capsule())
            .fixedSize()
    }
    private var tint: Color { status.tint }
}

// 고점에서 얼마나 빠졌는지를 기준선까지의 막대로 — 끝에 닿으면 팔 때.
struct DrawdownBar: View {
    let drawdown: Double     // 0.06
    let limit: Double        // 0.10
    var hitTint: Color = Theme.negative   // 끝에 닿았을 때 — 익절이면 초록, 손절이면 빨강
    var body: some View {
        let p = limit > 0 ? min(drawdown / limit, 1) : 0
        let tint: Color = p >= 1 ? hitTint : (p >= 0.7 ? .orange : Theme.textSecond.opacity(0.6))
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.textSecond.opacity(0.15))
                Capsule().fill(tint)
                    .frame(width: max(geo.size.height, geo.size.width * p))
                    .opacity(p > 0 ? 1 : 0)
            }
        }
        .frame(height: 6)
    }
}

// 매도 원칙을 정한 종목 한 줄 — 대시보드 카드와 전체 목록이 같이 쓴다.
struct SellSignalRow: View {
    let asset: Asset
    let status: SellWatch.Status
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // 이름 … 칩·가격 — 좁으면 칩·가격을 이름 아래 줄로 통째로 내린다.
            AdaptiveRow(spacing: 6) {
                Text(asset.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
            } trailing: {
                HStack(spacing: 6) {
                    SellSignalChip(status: status)
                    Text("\(Fmt.krw(status.price))원")
                        .font(.system(.caption, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .monospacedDigit()
                }
            }
            if status.floor != nil {
                DrawdownBar(drawdown: status.drawdown, limit: asset.trailingStopPct / 100, hitTint: status.tint)
            }
            Text(detail)
                .font(.caption2)
                .foregroundStyle(Theme.textSecond)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var detail: String {
        var parts: [String] = []
        if let floor = status.floor {
            let dd = Fmt.number((status.drawdown * 1000).rounded() / 10)
            switch status.signal {
            case .stopHit:
                parts.append(String(localized: "고점 \(Fmt.krw(status.peak))원에서 \(dd)% 빠져 기준(−\(Fmt.number(asset.trailingStopPct))%)을 넘었어요. 정한 대로 파세요"))
            default:
                let room = Fmt.number(((status.roomToFloor ?? 0) * 1000).rounded() / 10)
                parts.append(String(localized: "고점 대비 −\(dd)% · \(room)% 더 빠지면 팔 때(\(Fmt.krw(floor))원)"))
            }
        }
        if let target = status.target {
            if status.signal == .targetHit {
                parts.append(String(localized: "살 때 정한 목표가 \(Fmt.krw(target))원에 닿았어요"))
            } else {
                let up = Fmt.number(((status.toTarget ?? 0) * 1000).rounded() / 10)
                parts.append(String(localized: "목표가 \(Fmt.krw(target))원까지 +\(up)%"))
            }
        }
        return parts.joined(separator: " · ")
    }
}

// 매도 원칙 전체 — 급한 순서로. 누르면 그 종목의 원칙을 고친다.
struct SellSignalsView: View {
    /// 알림으로 들어왔을 때 그 종목 — 할 일 맨 위에 둔다.
    var focus: UUID? = nil
    var asSheet = false
    @Query(sort: \Asset.sortOrder) private var assets: [Asset]
    @State private var editing: Asset?
    @Environment(\.dismiss) private var dismiss

    private var watched: [(Asset, SellWatch.Status)] {
        assets.compactMap { a in SellWatch.status(a).map { (a, $0) } }
            .sorted { l, r in
                l.1.signal != r.1.signal ? l.1.signal < r.1.signal
                    : (l.1.roomToFloor ?? 1) < (r.1.roomToFloor ?? 1)
            }
    }
    private var unwatchable: [Asset] { assets.filter(SellWatch.isUnwatchable) }
    /// 원칙에 닿아 지금 손을 써야 하는 종목 — 알림 받은 종목이 맨 위.
    private var actionable: [(Asset, SellWatch.Status)] {
        watched.filter { $0.1.signal == .stopHit || $0.1.signal == .targetHit }
            .sorted { l, _ in l.0.key == focus }
    }
    /// 다시 살 때를 지켜보는 종목 — 다음 값에 가까운 순서.
    private var reentry: [(Asset, SellWatch.ReentryStatus)] {
        assets.compactMap { a in SellWatch.reentryStatus(a).map { (a, $0) } }
            .sorted { ($0.1.toNext ?? 1) < ($1.1.toNext ?? 1) }
    }
    /// 지금 살 몫이 있는 종목 — 알림 받은 종목이 맨 위.
    private var buyNow: [(Asset, SellWatch.ReentryStatus)] {
        reentry.filter { $0.1.buyNow != nil }.sorted { l, _ in l.0.key == focus }
    }

    var body: some View {
        List {
            if !actionable.isEmpty {
                Section {
                    ForEach(actionable, id: \.0.key) { a, st in
                        SellActionRow(asset: a, status: st, highlighted: a.key == focus) { editing = a }
                            .listRowBackground(a.key == focus ? Theme.negative.opacity(0.12) : Theme.surface)
                    }
                } header: {
                    Text("지금 할 일 \(actionable.count)개")
                } footer: {
                    Text("증권사 앱에서 지금 가격을 다시 보고 파세요. 판 다음엔 ‘팔았으면 기록하기’로 수량을 고쳐 두세요.")
                }
            }
            if !buyNow.isEmpty {
                Section {
                    ForEach(buyNow, id: \.0.key) { a, st in
                        ReentryActionRow(asset: a, status: st, highlighted: a.key == focus) { editing = a }
                            .listRowBackground(a.key == focus ? Theme.positive.opacity(0.12) : Theme.surface)
                    }
                } header: {
                    Text("지금 살 때 \(buyNow.count)개")
                } footer: {
                    Text("한 번에 다 사지 말고 3분의 1만 사세요. 산 다음엔 ‘샀으면 기록하기’로 매수를 남겨 두면, 산 날부터 고점을 새로 잡아 파는 원칙이 지켜요.")
                        .font(.body)
                }
            }
            if !reentry.isEmpty {
                Section {
                    ForEach(reentry, id: \.0.key) { a, st in
                        Button { editing = a } label: { ReentryRow(asset: a, status: st) }
                            .buttonStyle(.plain)
                            .listRowBackground(Theme.surface)
                    }
                } header: {
                    Text("다시 살 때를 기다리는 종목 \(reentry.count)개")
                } footer: {
                    Text("다 판 종목과 수량 0으로 넣은 관심 종목이에요. 판 뒤 가장 낮은 값에서 정한 만큼 오르면 3분의 1씩 나눠 사라고 알려 드려요.")
                        .font(.body)
                }
            }
            Section {
                ForEach(watched, id: \.0.key) { a, st in
                    Button { editing = a } label: { SellSignalRow(asset: a, status: st) }
                        .buttonStyle(.plain)
                        .listRowBackground(Theme.surface)
                }
            } header: {
                Text("지켜보는 종목 \(watched.count)개")
            } footer: {
                Text("앱을 열 때와 가끔 백그라운드에서 시세를 확인해요. 실시간은 아니니 알림을 받으면 증권사 앱에서 지금 가격을 다시 보고 파세요. 오를 땐 알리지 않고 고점만 따라 올라가요.")
            }
            if !unwatchable.isEmpty {
                Section {
                    ForEach(unwatchable, id: \.key) { a in
                        Button { editing = a } label: {
                            AdaptiveRow {
                                Text(a.name).foregroundStyle(Theme.textPrimary)
                            } trailing: {
                                Text(a.symbol.isEmpty ? "종목 코드 없음" : "자동 시세 꺼짐")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecond)
                            }
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Theme.surface)
                    }
                } header: {
                    Text("시세를 몰라 지켜보지 못하는 종목")
                } footer: {
                    Text("종목 코드를 넣고 자동 시세를 켜면 원칙대로 알려 드려요.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("매매 원칙")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if asSheet {
                ToolbarItem(placement: .confirmationAction) {
                    Button("닫기", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .sheet(item: $editing) { a in
            AssetEditor(asset: a, nextSortOrder: assets.count)
        }
        .overlay {
            if watched.isEmpty && unwatchable.isEmpty && reentry.isEmpty {
                ContentUnavailableView("지켜보는 종목이 없어요",
                                       systemImage: "bell.slash",
                                       description: Text("주식·펀드·코인을 열어 ‘팔 원칙’을 정하면 여기에 모여요."))
            }
        }
    }
}

// 원칙에 닿은 종목 하나 — 무엇을 해야 하는지 크게, 바로 기록할 수 있게.
struct SellActionRow: View {
    let asset: Asset
    let status: SellWatch.Status
    var highlighted = false
    let onRecord: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AdaptiveRow(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if highlighted {
                        Image(systemName: "bell.badge.fill")
                            .foregroundStyle(Theme.negative)
                    }
                    Text(asset.name)
                        .font(.headline)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2)
                }
            } trailing: {
                SellSignalChip(status: status)
            }
            Text(instruction)
                .font(.body.weight(.semibold))
                .foregroundStyle(status.tint)
                .fixedSize(horizontal: false, vertical: true)
            Text(holding)
                .font(.body)
                .foregroundStyle(Theme.textSecond)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: onRecord) {
                Label("팔았으면 기록하기", systemImage: "square.and.pencil")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 4)
    }

    private var instruction: String {
        guard status.signal == .stopHit else {
            return String(localized: "살 때 정한 목표가에 닿았어요. 원칙대로 팔 때예요")
        }
        switch status.exit {
        case .takeProfit?: return String(localized: "고점에서 정한 만큼 빠졌어요. 번 돈을 지키려면 지금 익절할 때예요")
        case .stopLoss?:   return String(localized: "정한 하락선 아래로 빠졌고 산 값보다 낮아요. 손실이 커지기 전에 손절할 때예요")
        case nil:          return String(localized: "고점에서 정한 만큼 빠졌어요. 원칙대로 팔 때예요")
        }
    }

    private var holding: String {
        let price = String(localized: "지금 \(Fmt.krw(status.price))원")
        guard asset.quantity > 0 else { return price }
        let unit = asset.assetClass == .crypto ? String(localized: "개") : String(localized: "shares.unit", defaultValue: "주")
        return String(localized: "보유 \(Fmt.trimNumber(asset.quantity))\(unit) · \(price)")
    }
}

// 매도 원칙 요약 카드 — 대시보드와 자산 탭이 같이 쓴다.
// 눈여겨볼 종목이 있으면 그 종목을, 없으면 "지금은 없어요" 를 한 줄로 먼저 말한다.
struct SellWatchCard: View {
    @Query(sort: \Asset.sortOrder) private var assets: [Asset]
    /// 눌렀을 때 '매도 원칙' 전체 화면을 연다. 이동은 카드를 담은 화면이 맡는다(아래 주석).
    @Binding var showingAll: Bool

    private var watched: [(Asset, SellWatch.Status)] {
        assets.compactMap { a in SellWatch.status(a).map { (a, $0) } }
            .sorted { l, r in
                l.1.signal != r.1.signal ? l.1.signal < r.1.signal
                    : (l.1.roomToFloor ?? 1) < (r.1.roomToFloor ?? 1)
            }
    }
    private var unwatchable: [Asset] { assets.filter(SellWatch.isUnwatchable) }
    /// 원칙을 걸 수 있는데 아직 안 건 종목(주식·펀드·코인).
    private var unruled: Int {
        assets.filter { SellWatch.supports($0.assetClass) && $0.amount > 0
            && $0.trailingStopPct <= 0 && $0.sellTargetPrice <= 0 }.count
    }

    /// 지금 살 몫이 있는 종목.
    private var buyNow: [(Asset, SellWatch.ReentryStatus)] {
        assets.compactMap { a in SellWatch.reentryStatus(a).map { (a, $0) } }
            .filter { $0.1.buyNow != nil }
    }

    /// 보여 줄 게 있을 때만 카드를 띄운다.
    static func hasContent(_ assets: [Asset]) -> Bool {
        assets.contains { (SellWatch.supports($0.assetClass) && $0.amount > 0) || SellWatch.isReentryWatched($0) }
    }

    var body: some View {
        let list = watched
        let alerts = list.filter { $0.1.signal != .holding }
        let buys = buyNow
        // NavigationLink 는 List 안에서 오른쪽에 화살표를 하나 더 붙여 카드 폭을 줄인다.
        // 카드에 이미 "전체 보기 ›" 가 있으니 버튼으로 두고, navigationDestination 은
        // List(지연 컨테이너) 밖 — 카드를 담은 화면의 NavigationStack 쪽에 둔다.
        Button { showingAll = true } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: alerts.isEmpty ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                        .font(.title3)
                        .foregroundStyle(alerts.isEmpty ? Theme.positive : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(headline(list: list, alerts: alerts))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(subline(list: list, alerts: alerts))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecond)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !buys.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "cart.fill.badge.plus")
                            .font(.title3)
                            .foregroundStyle(Theme.positive)
                        Text(buys.count == 1
                             ? String(localized: "\(buys[0].0.name), 다시 살 때예요")
                             : String(localized: "\(String(buys.count))개 종목을 다시 살 때예요"))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(buys.prefix(3), id: \.0.key) { a, st in
                        ReentryRow(asset: a, status: st)
                    }
                }
                if alerts.isEmpty {
                    // 그래도 기준선에 가장 가까운 종목 하나는 보여 준다.
                    if let first = list.first {
                        SellSignalRow(asset: first.0, status: first.1)
                    }
                } else {
                    ForEach(alerts.prefix(3), id: \.0.key) { a, st in
                        SellSignalRow(asset: a, status: st)
                    }
                    if alerts.count > 3 {
                        Text("외 \(alerts.count - 3)개")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecond)
                    }
                }
                AdaptiveRow {
                    if !unwatchable.isEmpty {
                        Text("시세를 몰라 못 보는 종목 \(unwatchable.count)개")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                } trailing: {
                    HStack(spacing: 4) {
                        Text("전체 보기")
                            .font(.caption.weight(.semibold))
                        Image(systemName: "chevron.forward")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(Theme.textSecond)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func headline(list: [(Asset, SellWatch.Status)], alerts: [(Asset, SellWatch.Status)]) -> String {
        if let top = alerts.first {
            return alerts.count == 1
                ? String(localized: "\(top.0.name), 눈여겨봐 주세요")
                : String(localized: "\(alerts.count)개 종목을 눈여겨봐 주세요")
        }
        if list.isEmpty { return String(localized: "아직 매도 원칙을 정한 종목이 없어요") }
        return String(localized: "지금은 매도를 눈여겨볼 종목이 없어요")
    }

    private func subline(list: [(Asset, SellWatch.Status)], alerts: [(Asset, SellWatch.Status)]) -> String {
        if !alerts.isEmpty {
            return alerts.contains { $0.1.signal == .stopHit || $0.1.signal == .targetHit }
                ? String(localized: "정해 둔 가격에 닿았어요. 원칙대로 할 때예요")
                : String(localized: "정해 둔 가격에 가까워지고 있어요")
        }
        if list.isEmpty {
            return String(localized: "종목을 눌러 고점 대비 하락이나 목표가를 정하면 팔 때를 알려 드려요")
        }
        if unruled > 0 {
            return String(localized: "\(list.count)개 모두 원칙 안쪽이에요 · 원칙 없는 종목 \(unruled)개")
        }
        return String(localized: "\(list.count)개 모두 원칙 안쪽이에요. 닿으면 알림으로 알려 드려요")
    }
}


// MARK: - 다시 사는 원칙

// 다음 몫까지 어디쯤인지 한 줄로 — 편집 화면과 목록이 같이 쓴다.
struct ReentryProgressText: View {
    let status: SellWatch.ReentryStatus
    var body: some View {
        Text(text).fixedSize(horizontal: false, vertical: true)
    }
    private var text: String {
        let s = status
        if let n = s.buyNow {
            return String(localized: "지금 \(Fmt.krw(s.price))원 · \(String(n))/3 몫을 살 때예요")
        }
        guard let next = s.nextTranche, let np = s.nextPrice else {
            return String(localized: "세 번 다 샀어요. 이제 파는 원칙이 지켜요")
        }
        let up = Fmt.number(((s.toNext ?? 0) * 1000).rounded() / 10)
        if s.stage == 0 {
            let rise = Fmt.number((s.riseFromTrough * 1000).rounded() / 10)
            return String(localized: "판 뒤 저점 \(Fmt.krw(s.trough))원에서 +\(rise)% · \(up)% 더 오르면(\(Fmt.krw(np))원) 1/3 살 때")
        }
        return String(localized: "1차 신호 \(Fmt.krw(s.base))원 · \(up)% 더 오르면(\(Fmt.krw(np))원) \(String(next))/3 살 때")
    }
}

// 다시 살 단계 칩 — 1/3 · 2/3 · 3/3.
struct ReentryChip: View {
    let status: SellWatch.ReentryStatus
    var body: some View {
        Text(label)
            .font(.body.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(tint)
            .background(tint.opacity(0.14), in: Capsule())
            .fixedSize()
    }
    private var tint: Color { status.buyNow != nil ? Theme.positive : Theme.textSecond }
    private var label: String {
        if let n = status.buyNow { return String(localized: "살 때 \(String(n))/3") }
        if status.stage == 0 { return String(localized: "기다리는 중") }
        return String(localized: "\(String(status.stage))/3 샀음")
    }
}

// 다시 살 때를 지켜보는 종목 한 줄.
struct ReentryRow: View {
    let asset: Asset
    let status: SellWatch.ReentryStatus
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AdaptiveRow(spacing: 6) {
                Text(asset.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
            } trailing: {
                ReentryChip(status: status)
            }
            if status.stage == 0, status.pct > 0 {
                // 저점에서 오른 만큼을 1차 선까지의 막대로.
                RiseBar(progress: min(status.riseFromTrough / (status.pct / 100), 1))
            }
            ReentryProgressText(status: status)
                .font(.body)
                .foregroundStyle(Theme.textSecond)
        }
    }
}

// 저점에서 오른 정도 — 끝에 닿으면 1차로 살 때.
struct RiseBar: View {
    let progress: Double
    var body: some View {
        let p = max(0, min(progress, 1))
        let tint: Color = p >= 1 ? Theme.positive : (p >= 0.7 ? .orange : Theme.textSecond.opacity(0.6))
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.textSecond.opacity(0.15))
                Capsule().fill(tint)
                    .frame(width: max(geo.size.height, geo.size.width * p))
                    .opacity(p > 0 ? 1 : 0)
            }
        }
        .frame(height: 6)
    }
}

// 지금 살 몫이 있는 종목 — 무엇을 해야 하는지 크게, 바로 기록할 수 있게.
struct ReentryActionRow: View {
    let asset: Asset
    let status: SellWatch.ReentryStatus
    var highlighted = false
    let onRecord: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AdaptiveRow(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if highlighted {
                        Image(systemName: "bell.badge.fill")
                            .foregroundStyle(Theme.positive)
                    }
                    Text(asset.name)
                        .font(.headline)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2)
                }
            } trailing: {
                ReentryChip(status: status)
            }
            Text(instruction)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.positive)
                .fixedSize(horizontal: false, vertical: true)
            ReentryProgressText(status: status)
                .font(.body)
                .foregroundStyle(Theme.textSecond)
            Button(action: onRecord) {
                Label("샀으면 기록하기", systemImage: "square.and.pencil")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 4)
    }

    private var instruction: String {
        if status.buyNow == 1 {
            return String(localized: "판 뒤 저점에서 정한 만큼 올랐어요. 3분의 1만 다시 살 때예요")
        }
        return String(localized: "1차 신호보다 더 올랐어요. 3분의 1을 더 살 때예요")
    }
}
