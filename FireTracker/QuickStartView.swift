//
//  QuickStartView.swift
//  FireTracker
//
//  30초 시작 — 질문 네 개로 "언제 그만둘 수 있나"를 바로 보여 준다.
//
//  예전 첫 화면은 "자산을 하나씩 등록하세요"였다. 그러면 답(퇴사일)을 보기 전에
//  주식·예금·부동산을 다 적어야 했고, 목표는 기본값(월 300만 원)이라 처음 보는
//  숫자가 내 것이 아니었다. 앱 이름이 약속하는 답을 먼저 주고, 자세히 적는 건 그다음.
//
//  질문은 두 장으로 나눠 묻는다 — 나(생활비 · 나이) → 돈(순자산 · 매달 모으는 돈) → 답.
//  첫 실행 온보딩도 이 화면 그대로다(`firstRun`): 앞에 "내 퇴사일은 언제일까?" 한 장과
//  통화를 고르는 한 장이 붙고(돈을 묻기 전에 단위부터), 닫기 대신 건너뛰기가 서고,
//  답이 나오면 그 숫자가 곧 내 첫 데이터다(RootView 가 띄운다).
//

import SwiftUI
import SwiftData

struct QuickStartView: View {
    /// 첫 실행 온보딩으로 열었다 — 소개 한 장 · 건너뛰기 · 이벤트.
    var firstRun = false

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var settingsList: [FireSettings]
    @Query(sort: \Asset.sortOrder) private var assets: [Asset]
    @AppStorage("appLockEnabled") private var lockEnabled = false
    @AppStorage(Onboarding.seenKey) private var hasSeenOnboarding = false

    @State private var step: Step
    /// 첫 실행에서 고르는 표기 통화 — 기기 지역의 통화를 미리 골라 둔다.
    @State private var currency = Currency.ofDevice
    @State private var monthlyLiving = ""
    @State private var age = ""
    @State private var retireAge = ""
    @State private var netWorth = ""
    @State private var monthlySaving = ""
    @State private var result: FireOutlook?
    @State private var reminderOn = MonthlyReminder.isEnabled

    private enum Step: Int { case intro, currency, me, money }

    init(firstRun: Bool = false) {
        self.firstRun = firstRun
        _step = State(initialValue: firstRun ? .intro : .me)
        #if DEBUG
        // `-onboardingStep 1~3`: 첫 실행 안내를 그 장에서 연다(화면 점검용). 출시 빌드에는 없다.
        if firstRun, let s = Step(rawValue: UserDefaults.standard.integer(forKey: "onboardingStep")), s != .intro {
            _step = State(initialValue: s)
        }
        #endif
    }

    /// 이미 자산을 적어 둔 사람에겐 순자산을 다시 묻지 않는다 — 적어 둔 게 정답이다.
    private var asksNetWorth: Bool { assets.isEmpty }

    private var canSubmit: Bool {
        (Double(monthlyLiving) ?? 0) > 0 && (Int(age) ?? 0) > 0
    }

    var body: some View {
        NavigationStack {
            Group {
                if let result {
                    resultView(result)
                } else {
                    switch step {
                    case .intro: intro
                    case .currency: currencyForm
                    case .me: meForm
                    case .money: moneyForm
                    }
                }
            }
            .id(result == nil ? step.rawValue : -1)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                              removal: .move(edge: .leading).combined(with: .opacity)))
            .background(Theme.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // 온보딩의 마지막 장(답)에는 건너뛸 것이 없다 — 아래 단추로 시작한다.
                if !(firstRun && result != nil) {
                    ToolbarItem(placement: .cancellationAction) {
                        if firstRun {
                            Button("건너뛰기") { skip() }
                        } else {
                            Button("닫기", systemImage: "xmark") { dismiss() }
                        }
                    }
                }
            }
        }
        .interactiveDismissDisabled(firstRun)
        .onAppear(perform: prefill)
        #if DEBUG
        // 통화 장을 건너뛰고 열었으면 그 장의 '다음'이 하는 일을 대신 한다.
        .onAppear { if firstRun, step.rawValue > Step.currency.rawValue { settings.use(currency) } }
        #endif
        // 질문에 답하는 사이 iCloud 에서 내 자산이 내려오면 이미 쓰던 사람이다 — 조용히 닫는다.
        // (답을 내며 넣는 순자산 한 줄은 result 와 함께 들어오므로 여기 걸리지 않는다.)
        .onChange(of: assets.isEmpty) { _, empty in
            guard firstRun, !empty, result == nil else { return }
            hasSeenOnboarding = true
            dismiss()
        }
    }

    private func go(_ next: Step) {
        dismissKeyboard()
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { step = next }
    }

    // MARK: 소개 (첫 실행에만)

    private var intro: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(Theme.accentText)
                    .accessibilityHidden(true)
                    .padding(.top, 48)
                Text("내 퇴사일은 언제일까?")
                    .font(.title.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("질문 몇 개에 답하면, 지금 모으는 속도로 언제 회사를 그만둘 수 있는지 바로 알려 드려요.")
                    .font(.body)
                    .foregroundStyle(Theme.textSecond)
                    .multilineTextAlignment(.center)
                Text("대략적인 숫자면 충분해요. 나중에 언제든 고칠 수 있어요.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecond)
                    .multilineTextAlignment(.center)

                primaryButton("시작하기") { go(.currency) }
                    .padding(.top, 16)
            }
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.gutter).padding(.vertical, 16)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: 통화 (첫 실행에만) — 돈을 묻기 전에 단위부터

    private var currencyForm: some View {
        Form {
            header("어떤 통화로 볼까요?", at: .currency,
                   note: "금액을 적고 볼 때 쓰는 단위예요. 설정에서 언제든 바꿀 수 있어요.")

            Section {
                Picker(selection: $currency) {
                    ForEach(Currency.all) { c in
                        Text(verbatim: c.label).tag(c)
                    }
                } label: {
                    Text("통화")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                }
                .tint(Theme.accentText)
            }

            Section {
                primaryButton("다음") {
                    settings.use(currency)
                    go(.me)
                }
                .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
    }

    // MARK: 질문 — 나

    private var meForm: some View {
        Form {
            header("언제 그만둘 수 있을까요?", at: .me,
                   note: firstRun ? nil : "대략적인 숫자면 충분해요. 나중에 언제든 고칠 수 있어요.")

            Section {
                moneyField(String(localized: "은퇴 후 한 달 생활비"), hint: 3_000_000, text: $monthlyLiving)
            } footer: {
                Text("일을 그만둔 뒤 매달 쓰고 싶은 돈이에요. 지금 생활비를 떠올리면 쉬워요.")
            }

            Section {
                ageField(String(localized: "지금 나이"), text: $age)
                ageField(String(localized: "그만두고 싶은 나이 (선택)"), text: $retireAge)
            }

            Section {
                primaryButton("다음") { go(.money) }
                    .disabled(!canSubmit)
                    .listRowBackground(Color.clear)
                if firstRun {
                    Button("이전") { go(.currency) }
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecond)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .keyboardDismissable()
    }

    // MARK: 질문 — 돈

    private var moneyForm: some View {
        Form {
            header("얼마나 모으고 있나요?", at: .money)

            Section {
                if asksNetWorth {
                    moneyField(String(localized: "지금 순자산 (대략)"), hint: 50_000_000, text: $netWorth)
                }
                moneyField(String(localized: "매달 모으는 돈"), hint: 1_500_000, text: $monthlySaving)
            } footer: {
                Text(asksNetWorth
                     ? "순자산은 예금·주식·집 같은 자산에서 빚을 뺀 금액이에요. 매달 모으는 돈은 월급에서 생활비를 쓰고 남는 돈이에요."
                     : "순자산은 자산 탭에 적어 둔 값을 그대로 써요. 매달 모으는 돈은 월급에서 생활비를 쓰고 남는 돈이에요.")
            }

            Section {
                primaryButton("내 퇴사일 보기", action: submit)
                    .disabled(!canSubmit)
                    .listRowBackground(Color.clear)
                Button("이전") { go(.me) }
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecond)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .keyboardDismissable()
    }

    /// 질문 장의 머리 — 제목과 몇 장 중 몇째인지 보이는 막대. 첫 실행은 통화까지 세 장, 그 밖은 두 장.
    private func header(_ title: LocalizedStringKey, at step: Step, note: LocalizedStringKey? = nil) -> some View {
        let first: Step = firstRun ? .currency : .me
        return Section {
            VStack(alignment: .leading, spacing: 10) {
                ProgressView(value: Double(step.rawValue - first.rawValue + 1),
                             total: Double(Step.money.rawValue - first.rawValue + 1))
                    .tint(Theme.accentText)
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let note {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecond)
                }
            }
            .listRowBackground(Color.clear)
        }
    }

    private func primaryButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.accent)
        .foregroundStyle(Color.black)
    }

    // MARK: 결과

    private func resultView(_ o: FireOutlook) -> some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 10) {
                    Image(systemName: "flame.fill")
                        .font(.system(.largeTitle))
                        .foregroundStyle(Theme.accentText)
                    Text("지금 속도라면")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecond)
                    if let date = o.date {
                        Text(Self.monthText(date))
                            .font(.system(.largeTitle, design: .rounded, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Text(o.ageAtFire.map { "\(Fmt.years(o.years)) 뒤, \($0)세에 그만둘 수 있어요" }
                             ?? "\(Fmt.years(o.years)) 뒤에 그만둘 수 있어요")
                            .font(.headline)
                            .foregroundStyle(Theme.accentText)
                            .multilineTextAlignment(.center)
                        if let gap = retireGapText(o) {
                            Text(gap)
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecond)
                                .multilineTextAlignment(.center)
                        }
                    } else {
                        Text("아직 닿지 않아요")
                            .font(.system(.title, design: .rounded, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("지금 모으는 속도로는 80년 안에 목표에 닿지 않아요. 매달 모으는 돈을 늘리거나 생활비 목표를 줄여 보세요.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecond)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.top, 12)

                VStack(alignment: .leading, spacing: 10) {
                    row(String(localized: "목표 금액"), Fmt.money(o.fireNumber))
                    row(String(localized: "지금 순자산"), Fmt.money(o.netWorth))
                    row(String(localized: "매달 모으는 돈"), Fmt.money(o.monthlySavings))
                    Text("목표 금액은 한 해 생활비를 \(Fmt.percent(settingsList.first?.safeWithdrawalRate ?? 0.04, fraction: 1))로 나눈 값이에요(해마다 이만큼 꺼내 써도 원금이 오래 버티는 수준). 모은 돈은 연 \(Fmt.percent(o.annualReturn, fraction: 0))로 불어난다고 가정했어요. 여정 탭 ‘내 목표’에서 바꿀 수 있어요.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecond)
                }
                .cardStyle()

                VStack(spacing: 10) {
                    if !reminderOn {
                        Button {
                            Task {
                                let summary = o.summary(goalConfigured: true, locked: lockEnabled)
                                reminderOn = await MonthlyReminder.enable(summary: summary)
                            }
                        } label: {
                            Label("매달 1일에 퇴사각 알려 주기", systemImage: "bell.badge")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Theme.surfaceHigh)
                                .foregroundStyle(Theme.textPrimary)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    } else {
                        Label("매달 1일에 알려 드릴게요", systemImage: "checkmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(Theme.positive)
                    }

                    Button {
                        AppRouter.shared.selectedTab = AppRouter.Tab.assets
                        dismiss()
                    } label: {
                        Text("자산을 하나씩 적어 더 정확하게")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Theme.accent)
                            .foregroundStyle(Color.black)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    Button("대시보드에서 보기") { dismiss() }
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecond)
                        .padding(.top, 2)
                }
            }
            .padding(.horizontal, Theme.gutter).padding(.vertical, 16)
        }
        .scrollIndicators(.hidden)
    }

    private func row(_ title: String, _ value: String) -> some View {
        AdaptiveRow {
            Text(title).font(.subheadline).foregroundStyle(Theme.textSecond)
        } trailing: {
            Text(value)
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
        }
    }

    private func retireGapText(_ o: FireOutlook) -> String? {
        guard let target = Int(retireAge), target > 0, let at = o.ageAtFire else { return nil }
        if at < target { return String(localized: "원하던 \(target)세보다 \(target - at)년 빨라요") }
        if at > target { return String(localized: "원하던 \(target)세보다 \(at - target)년 늦어요") }
        return String(localized: "원하던 \(target)세에 딱 맞아요")
    }

    static func monthText(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = .gregorian
        f.setLocalizedDateFormatFromTemplate("yyyyMMMM")
        return f.string(from: date)
    }

    // MARK: 읽기 · 쓰기

    /// 이미 넣어 둔 값이 있으면 채워서 연다(다시 계산하러 온 사람).
    private func prefill() {
        guard let s = settingsList.first, s.goalConfigured else { return }
        monthlyLiving = String(Int(s.targetAnnualExpense / 12))
        if s.currentAge > 0 { age = String(s.currentAge) }
        if s.targetRetireAge > 0 { retireAge = String(s.targetRetireAge) }
        if s.plannedMonthlySavings > 0 { monthlySaving = String(Int(s.plannedMonthlySavings)) }
    }

    /// 설정 한 벌 — 아직 없으면 만든다.
    private var settings: FireSettings {
        if let existing = settingsList.first { return existing }
        let made = FireSettings()
        context.insert(made)
        return made
    }

    private func submit() {
        let settings = settings
        settings.targetAnnualExpense = (Double(monthlyLiving) ?? 0) * 12
        settings.currentAge = Int(age) ?? 0
        let target = Int(retireAge) ?? 0
        settings.targetRetireAge = target > settings.currentAge ? target : 0
        settings.plannedNetSavings = Double(monthlySaving) ?? 0

        // 자산이 하나도 없으면 대략적인 순자산을 한 줄로 넣어 둔다. 자산 탭에서
        // 종류별로 나눠 적으면 이 줄을 지우면 된다(이름이 그렇게 말한다).
        var catalogNet = assets.reduce(0) { $0 + $1.netValue }
        if asksNetWorth, let nw = Double(netWorth), nw > 0 {
            context.insert(Asset(name: String(localized: "대략적인 순자산 (나눠 적으면 지우세요)"),
                                 assetClass: .other, amount: nw))
            catalogNet = nw
            AppUsage.log(.assetAdded)
        }
        guard context.saveReporting(String(localized: "목표")) else { return }
        FireSettings.markGoalConfigured()
        // 첫 실행 안내를 끝까지 왔다 — 방금 낸 답이 곧 내 첫 데이터다.
        if firstRun, !hasSeenOnboarding {
            hasSeenOnboarding = true
            AppUsage.log(.onboardingCompleted)
        }

        withAnimation { result = FireOutlook(netWorth: catalogNet, settings: settings) }
    }

    private func skip() {
        // 통화 장까지 가지 않고 건너뛰어도 기기 지역의 통화로 시작한다 — 원화가 아닌 나라에서 '원'으로 열리지 않게.
        if firstRun, let s = settingsList.first, !s.goalConfigured, s.currency != currency {
            s.use(currency)
            try? context.save()
        }
        if !hasSeenOnboarding {
            hasSeenOnboarding = true
            AppUsage.log(.onboardingSkipped)
        }
        dismiss()
    }

    /// 힌트는 원화 크기로 받아 표기 통화의 크기로 보인다(300만원 → 3,000달러).
    private func moneyField(_ title: String, hint: Double, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                if let v = Double(text.wrappedValue), v > 0 {
                    Text("= \(Fmt.money(v))")
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecond)
                }
            }
            HStack(spacing: 6) {
                TextField(Fmt.full(Currency.current.sized(hint)), text: text.commaGrouped)
                    .accessibilityLabel(title)
                    .keyboardType(.numberPad)
                    .font(.system(.body, design: .rounded))
                    .fixedSize()   // 단위가 금액 바로 옆에 붙게
                Text(Fmt.unit).foregroundStyle(Theme.textSecond)
                Spacer(minLength: 0)
            }
            .inputBox()
        }
        .padding(.vertical, 2)
    }

    private func ageField(_ title: String, text: Binding<String>) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            TextField("0", text: text)
                .keyboardType(.numberPad)
                .accessibilityLabel(title)
                .multilineTextAlignment(.trailing)
                .font(.system(.body, design: .rounded))
                .frame(maxWidth: 60)
            Text("세").foregroundStyle(Theme.textSecond)
        }
    }
}
