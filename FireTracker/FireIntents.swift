//
//  FireIntents.swift
//  FireTracker
//
//  "퇴사각, 퇴사까지 얼마나 남았어?" — 대시보드와 같은 계산(FireOutlook)으로 남은 기간과
//  목표에 얼마나 다가왔는지 알려 준다.
//
//  자산은 이름과 종류만 Siri · Spotlight 에 싣는다(iOS 18+). 금액은 싣지 않는다. 누르면 그 자산이 열린다.
//  앱 잠금을 켜 두면 자산을 내보이지 않는다 — 잠금 밖에서 무엇을 가졌는지 보이면 안 된다.
//
//  "퇴사각 주식 금액 고쳐 줘" — 자산 하나의 금액을 앱을 열지 않고 고친다(자산 편집과 같은 값, 같은 오늘 기록).
//  "퇴사각 순자산 얼마야" — 대시보드와 같은 순자산 · 쓸 수 있는 돈을 말하고 순자산을 돌려준다.
//  금액을 말하거나 고치는 일은 기기 잠금을 푼 뒤에만, 앱 잠금을 켰으면 하지 않는다.
//

import AppIntents
import CoreSpotlight
import Foundation
import SwiftData

struct FireCountdownIntent: AppIntent {
    static let title = LocalizedStringResource("퇴사까지 남은 기간", comment: "Siri: how long until financial independence")
    static let description = IntentDescription(
        LocalizedStringResource("목표 자산까지 남은 기간과 지금 얼마나 다가왔는지 알려 줍니다.", comment: "Siri: FIRE countdown description")
    )

    @Dependency private var container: ModelContainer

    /// 목표 달성률(%)을 돌려준다 — 금액이 아니라서 잠금 없이도 말한다(위젯과 같은 원칙).
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let context = ModelContext(container)
        guard let settings = try? context.fetch(FetchDescriptor<FireSettings>()).first, settings.goalConfigured else {
            return .result(value: 0, dialog: IntentDialog(LocalizedStringResource("먼저 앱에서 목표를 정해 주세요.", comment: "Siri: no goal yet")))
        }
        let outlook = FireOutlook(netWorth: Totals(context).netWorth, settings: settings)

        let percent = Int((min(outlook.progress, 1) * 100).rounded())
        if outlook.progress >= 1 {
            return .result(value: 100, dialog: IntentDialog(LocalizedStringResource("목표에 닿았어요. 언제든 퇴사할 수 있어요.", comment: "Siri: goal reached")))
        }
        guard let years = outlook.years else {
            return .result(value: percent, dialog: IntentDialog(LocalizedStringResource("지금 저축으로는 목표에 닿지 않아요. 목표의 \(percent)%까지 왔어요.", comment: "Siri: goal not reachable with current savings. Argument is percent")))
        }
        return .result(value: percent, dialog: IntentDialog(LocalizedStringResource("퇴사까지 \(Fmt.years(years)) 남았어요. 목표의 \(percent)%까지 왔어요.", comment: "Siri: time to FIRE. Arguments: duration, percent")))
    }
}

/// 대시보드와 같은 합계: 자산 목록이 있으면 그 합, 없으면 마지막 기록.
struct Totals {
    let netWorth: Double
    let liquid: Double

    init(_ context: ModelContext) {
        let assets = (try? context.fetch(FetchDescriptor<Asset>())) ?? []
        if assets.isEmpty {
            let latest = try? context.fetch(FetchDescriptor<NetWorthSnapshot>(sortBy: [SortDescriptor(\.date, order: .reverse)])).first
            netWorth = latest?.netWorth ?? 0
            liquid = latest?.liquidNetWorth ?? 0
        } else {
            netWorth = assets.reduce(0) { $0 + $1.netValue }
            liquid = assets.reduce(0) { $0 + $1.liquidValue }
        }
    }
}

/// 앱 잠금을 켜 두었는가 — 켰으면 Siri 로 금액을 말하거나 고치지 않는다.
private var appLockOn: Bool { UserDefaults.standard.bool(forKey: "appLockEnabled") }

/// "순자산 얼마야" — 순자산과 그중 바로 쓸 수 있는 돈. 순자산을 돌려준다.
struct NetWorthIntent: AppIntent {
    static let title = LocalizedStringResource("순자산", comment: "Siri: my net worth")
    static let description = IntentDescription(
        LocalizedStringResource("대시보드와 같은 순자산과 바로 쓸 수 있는 돈을 알려 줍니다. 기기 잠금을 푼 뒤에만 답합니다.", comment: "Siri: net worth description")
    )
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var container: ModelContainer

    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        guard !appLockOn else {
            return .result(value: 0, dialog: IntentDialog(LocalizedStringResource("앱 잠금이 켜져 있어 Siri 로는 금액을 알려 드리지 않아요.", comment: "Siri: app lock is on, amounts are not spoken")))
        }
        let totals = Totals(ModelContext(container))
        return .result(value: totals.netWorth, dialog: IntentDialog(LocalizedStringResource("순자산은 \(Fmt.money(totals.netWorth))이에요. 그중 바로 쓸 수 있는 돈은 \(Fmt.money(totals.liquid))이에요.", comment: "Siri: net worth. Arguments: net worth, spendable money")))
    }
}

/// "주식 금액 고쳐 줘" — 자산 하나의 금액을 고친다. 자산 편집 화면의 금액 칸과 같은 값(표기 통화 그대로)이고,
/// 고친 뒤 오늘 기록도 화면에서 고칠 때처럼 새로 쓴다. 시세로 셈하는 자산은 수량이 원본이라 고치지 않는다.
struct UpdateAssetAmountIntent: AppIntent {
    static let title = LocalizedStringResource("자산 금액 고치기", comment: "Siri: change an asset's amount")
    static let description = IntentDescription(
        LocalizedStringResource("고른 자산의 금액을 새 값으로 고칩니다. 기기 잠금을 푼 뒤에만 합니다.", comment: "Siri: update asset amount description")
    )
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: LocalizedStringResource("자산", comment: "Siri: asset parameter"),
               requestValueDialog: IntentDialog(LocalizedStringResource("어떤 자산을 고칠까요?", comment: "Siri: asks which asset to change")))
    var asset: AssetEntity

    @Parameter(title: LocalizedStringResource("금액", comment: "Siri: new amount parameter"),
               requestValueDialog: IntentDialog(LocalizedStringResource("얼마로 고칠까요?", comment: "Siri: asks for the new amount")))
    var amount: Double

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$asset) 금액을 \(\.$amount)(으)로 고치기")
    }

    @Dependency private var container: ModelContainer

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        guard !appLockOn else {
            return .result(value: 0, dialog: IntentDialog(LocalizedStringResource("앱 잠금이 켜져 있어 Siri 로는 금액을 고치지 않아요.", comment: "Siri: app lock is on, amounts are not changed")))
        }
        let context = container.mainContext
        let id = asset.id
        guard let target = try? context.fetch(FetchDescriptor<Asset>(predicate: #Predicate { $0.key == id })).first else {
            return .result(value: 0, dialog: IntentDialog(LocalizedStringResource("그 자산을 찾지 못했어요.", comment: "Siri: asset not found")))
        }
        guard !target.autoPriced else {
            return .result(value: target.amount, dialog: IntentDialog(LocalizedStringResource("\(target.name)의 금액은 시세로 셈해요. 수량은 앱에서 고쳐 주세요.", comment: "Siri: auto-priced asset, change quantity in the app. Argument is the asset name")))
        }
        guard amount >= 0 else {
            return .result(value: target.amount, dialog: IntentDialog(LocalizedStringResource("금액은 0보다 작을 수 없어요.", comment: "Siri: amount can't be negative")))
        }
        target.amount = amount
        guard context.saveReporting(String(localized: "자산")) else {
            return .result(value: target.amount, dialog: IntentDialog(LocalizedStringResource("저장하지 못했어요. 앱에서 다시 해 주세요.", comment: "Siri: save failed")))
        }
        // 화면에서 고칠 때처럼 오늘 기록을 새로 쓴다 (RootView 가 떠 있지 않아도 남게).
        let assets = (try? context.fetch(FetchDescriptor<Asset>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let snapshots = (try? context.fetch(FetchDescriptor<NetWorthSnapshot>(sortBy: [SortDescriptor(\.date)]))) ?? []
        let settings = (try? context.fetch(FetchDescriptor<FireSettings>()).first) ?? FireSettings()
        RefreshManager().upsertCurrentPeriodSnapshot(assets: assets, settings: settings, snapshots: snapshots, context: context)
        return .result(value: amount, dialog: IntentDialog(LocalizedStringResource("\(target.name) 금액을 \(Fmt.money(amount))으로 고쳤어요.", comment: "Siri: asset amount updated. Arguments: asset name, new amount")))
    }
}

// MARK: - 자산

struct AssetEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("자산", comment: "Siri/Spotlight: one asset the user holds")
    )
    static let defaultQuery = AssetQuery()

    let id: UUID
    let name: String
    let kind: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(kind)")
    }

    init(_ asset: Asset) {
        id = asset.key
        name = asset.name
        kind = asset.displayClassLabel
    }
}

@available(iOS 18.0, *)
extension AssetEntity: IndexedEntity {
    var attributeSet: CSSearchableItemAttributeSet {
        let set = defaultAttributeSet
        set.keywords = [kind]
        return set
    }
}

struct AssetQuery: EntityStringQuery {
    @Dependency private var container: ModelContainer

    func entities(for identifiers: [UUID]) async throws -> [AssetEntity] {
        let wanted = Set(identifiers)
        return AssetLibrary.assets(in: container).filter { wanted.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [AssetEntity] {
        let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        func matches(_ s: String) -> Bool { s.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        return AssetLibrary.assets(in: container).filter { matches($0.name) || matches($0.kind) }
    }

    func suggestedEntities() async throws -> [AssetEntity] {
        AssetLibrary.assets(in: container)
    }
}

/// 자산을 연다. Spotlight · Siri 결과를 누르면 여기로 온다.
struct OpenAssetIntent: OpenIntent {
    static let title = LocalizedStringResource("자산 열기", comment: "Siri/Spotlight: open an asset")
    static let description = IntentDescription(
        LocalizedStringResource("고른 자산을 앱에서 엽니다.", comment: "Siri: open asset description")
    )

    @Parameter(title: LocalizedStringResource("자산", comment: "Siri: asset parameter"),
               description: LocalizedStringResource("열 자산. 이름이나 종류로 찾습니다.", comment: "Siri: asset parameter description"))
    var target: AssetEntity

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.selectedTab = AppRouter.Tab.assets
        AppRouter.shared.openAsset = target.id
        return .result()
    }
}

enum AssetLibrary {
    /// 자산 탭과 같은 순서. 이름이 빈 것은 뺀다. 앱 잠금을 켰으면 아무것도 내보이지 않는다.
    static func assets(in container: ModelContainer) -> [AssetEntity] {
        guard !UserDefaults.standard.bool(forKey: "appLockEnabled") else { return [] }
        let descriptor = FetchDescriptor<Asset>(sortBy: [SortDescriptor(\.sortOrder)])
        return ((try? ModelContext(container).fetch(descriptor)) ?? [])
            .filter { !$0.name.isEmpty }
            .map(AssetEntity.init)
    }

    /// Spotlight 에 싣는 자산을 지금 것에 맞춘다. 앱을 열 때와 뒤로 보낼 때 부른다.
    static func reindex(_ container: ModelContainer) async {
        guard #available(iOS 18.0, *) else { return }
        let index = CSSearchableIndex.default()
        try? await index.deleteAppEntities(ofType: AssetEntity.self)
        try? await index.indexAppEntities(assets(in: container))
    }
}

// MARK: - Siri 문구

struct FireTrackerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: FireCountdownIntent(),
            phrases: ["When can I quit my job in \(.applicationName)", "How long until I can quit in \(.applicationName)", "\(.applicationName) countdown"],
            shortTitle: "FIRE Countdown",
            systemImageName: "flame"
        )
        AppShortcut(
            intent: UpdateAssetAmountIntent(),
            phrases: [
                "Update one of my assets in \(.applicationName)",
                "Update \(\.$asset) in \(.applicationName)",
                "Change an asset amount in \(.applicationName)"
            ],
            shortTitle: LocalizedStringResource("자산 금액 고치기", comment: "Siri: change an asset's amount"),
            systemImageName: "pencil"
        )
        AppShortcut(
            intent: NetWorthIntent(),
            phrases: [
                "How much am I worth in \(.applicationName)",
                "What’s my net worth in \(.applicationName)",
                "\(.applicationName) net worth"
            ],
            shortTitle: LocalizedStringResource("순자산", comment: "Siri: my net worth"),
            systemImageName: "wonsign.circle"
        )
    }
}
