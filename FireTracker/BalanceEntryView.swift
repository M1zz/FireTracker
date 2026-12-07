import SwiftUI
import SwiftData

/// 월말에 여러 계좌 잔액을 한 화면에서 차례로 고친다.
/// 시세로 매기지 않는(직접 넣는) 자산만 칸으로 세우고, 탭 · 리턴으로 다음 칸, 마지막 칸의 리턴이나 ⌘S 로 저장한다.
/// 저장하면 자산 금액이 바뀌고, 오늘 기록은 RootView 가 저절로 갱신한다 — iCloud 를 켰으면 다른 기기로도 간다.
struct BalanceEntryView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Asset.sortOrder) private var allAssets: [Asset]
    @State private var amounts: [UUID: String] = [:]
    @FocusState private var focus: UUID?

    private var assets: [Asset] { allAssets.filter { !$0.autoPriced } }

    /// 고친 칸을 넣은 순자산 — 시세 자산은 지금 값 그대로.
    private var newNetWorth: Double {
        allAssets.reduce(0) { sum, a in
            guard let text = amounts[a.key], let v = Double(text) else { return sum + a.netValue }
            return sum + (a.isDebt ? -v : v)
        }
    }
    private var oldNetWorth: Double { allAssets.reduce(0) { $0 + $1.netValue } }

    var body: some View {
        NavigationStack {
            Form {
                if assets.isEmpty {
                    Text("직접 넣는 자산이 없어요. 시세로 매기는 자산은 저절로 갱신돼요.")
                        .foregroundStyle(Theme.textSecond)
                } else {
                    Section {
                        ForEach(assets) { asset in
                            row(asset)
                        }
                    } footer: {
                        #if os(macOS)
                        Text("탭이나 리턴으로 다음 칸으로 넘어가요. 마지막 칸에서 리턴을 누르면 저장해요.")
                        #endif
                    }
                    Section {
                        HStack {
                            Text("순자산")
                            Spacer()
                            let change = newNetWorth - oldNetWorth
                            if abs(change) >= 1 {
                                DeltaChip(text: Fmt.money(abs(change)), up: change > 0,
                                          tint: change > 0 ? Theme.rise : Theme.fall)
                            }
                            Text(Fmt.money(newNetWorth))
                                .font(.system(.body, design: .rounded).weight(.semibold))
                                .monospacedDigit()
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("잔액 입력")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장", action: save)
                        .keyboardShortcut("s", modifiers: .command)
                        .disabled(assets.isEmpty)
                }
            }
            .onAppear {
                for a in assets { amounts[a.key] = String(Int64(a.amount.rounded())) }
                focus = assets.first?.key
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 420)
        #endif
    }

    private func row(_ asset: Asset) -> some View {
        LabeledContent {
            TextField(asset.isDebt ? "남은 대출 잔액 (\(Fmt.unit))" : "금액 (\(Fmt.unit))", text: binding(asset.key).commaGrouped)
                .keyboardType(.numberPad)
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .focused($focus, equals: asset.key)
                .onSubmit { next(after: asset.key) }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(asset.name.isEmpty ? asset.displayClassLabel : asset.name)
                if !asset.name.isEmpty {
                    Text(asset.displayClassLabel)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecond)
                }
            }
        }
    }

    private func binding(_ key: UUID) -> Binding<String> {
        Binding(get: { amounts[key] ?? "" }, set: { amounts[key] = $0 })
    }

    private func next(after key: UUID) {
        guard let i = assets.firstIndex(where: { $0.key == key }) else { return }
        if i + 1 < assets.count { focus = assets[i + 1].key } else { save() }
    }

    private func save() {
        for asset in assets {
            guard let text = amounts[asset.key], let v = Double(text), v != asset.amount else { continue }
            asset.amount = v
        }
        if context.hasChanges { context.saveReporting(String(localized: "잔액")) }
        dismiss()
    }
}
