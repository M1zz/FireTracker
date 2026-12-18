//
//  TakeHomeView.swift
//  FireTracker
//
//  세후 계산의 화면 — 계산기 가정 카드의 세금 줄과, 그 숫자가 어디서 나왔는지 보여 주는 근거 화면.
//  규칙과 계산은 TakeHome.swift 에 있다.
//

import SwiftUI
import LeeoKit

/// 계산기 가정 카드의 세금 줄 — 기준 나라를 고르고, 세후 값을 보고, 계산 근거를 연다.
struct TakeHomeRow: View {
    let gross: Double
    @Binding var saved: String

    var body: some View {
        let country = TakeHome.country(saved: saved)
        let choices = TakeHome.choices
        VStack(alignment: .leading, spacing: 8) {
            if !choices.isEmpty {
                HStack {
                    Text("세금 기준 나라")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 8)
                    Picker("세금 기준 나라", selection: Binding(get: { country?.region ?? TakeHome.off }, set: { saved = $0 })) {
                        ForEach(choices) { Text($0.name).tag($0.region) }
                        Text("세금 계산 안 함").tag(TakeHome.off)
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .tint(Theme.accentText)
                }
            }
            if let country {
                let net = country.breakdown(gross).net
                Text("세후 연 \(Fmt.money(net)) · 월 \(Fmt.money(net / 12))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let caveat = country.caveat { TakeHomeCaveat(caveat: caveat) }
                NavigationLink {
                    TakeHomeBasisView(country: country, gross: gross)
                } label: {
                    Label("계산 근거", systemImage: "list.bullet.rectangle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accentText)
                }
            } else {
                Text("세금을 계산하지 않아요. 연봉 칸에 세후 금액을 적어 주세요.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecond)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// 결과를 크게 바꾸는 가정 · 빠진 것 한 줄 — 세금 줄과 근거 화면 맨 위에 같은 모양으로.
private struct TakeHomeCaveat: View {
    let caveat: TakeHome.Caveat

    var body: some View {
        Label(caveat.text, systemImage: "exclamationmark.circle")
            .font(.caption.weight(.medium))
            .foregroundStyle(Color("OrangeText"))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// 계산 근거 — 내 연봉에서 무엇을 얼마나 뗐는지, 어떤 요율과 구간을 썼는지, 어디서 온 숫자인지.
struct TakeHomeBasisView: View {
    let country: TakeHome.Country
    let gross: Double
    @State private var showFeedback = false

    var body: some View {
        let b = country.breakdown(gross)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SimInfoCard(title: String(localized: "\(country.name) · \(country.year) 기준")) {
                    Text("독신 · 부양가족 없음 · 일반 근로자 · 표준 공제만 넣어 계산했어요.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecond)
                        .fixedSize(horizontal: false, vertical: true)
                    if let caveat = country.caveat { TakeHomeCaveat(caveat: caveat) }
                }

                SimInfoCard(title: String(localized: "내 연봉으로 계산하면")) {
                    row(String(localized: "세전 연봉"), Fmt.moneyFull(b.gross))
                    ForEach(b.lines) { line in
                        // 받는 돈(음수 줄)은 더하기로 적는다.
                        row(line.name, line.amount < 0 ? "+\(Fmt.moneyFull(-line.amount))" : "−\(Fmt.moneyFull(line.amount))",
                            tint: Theme.textSecond)
                    }
                    Divider().overlay(Theme.hairline)
                    row(String(localized: "세후 연봉"), Fmt.moneyFull(b.net), bold: true)
                    row(String(localized: "세금과 보험료로 나가는 비율"), Fmt.percent(b.rate), tint: Theme.textSecond)
                }

                SimInfoCard(title: String(localized: "적용한 요율과 구간")) {
                    ForEach(country.basis) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(group.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.textPrimary)
                            ForEach(group.rows) { r in
                                row(r.name, r.value, tint: Theme.textSecond)
                            }
                        }
                        .padding(.top, 4)
                    }
                }

                if !country.excluded.isEmpty {
                    SimInfoCard(title: String(localized: "넣지 않은 것")) {
                        ForEach(country.excluded, id: \.self) { item in
                            Label(item.text, systemImage: "minus")
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecond)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                SimInfoCard(title: String(localized: "출처")) {
                    ForEach(country.sources) { s in
                        if let url = URL(string: s.url) {
                            Link(destination: url) {
                                Label(s.title, systemImage: "arrow.up.forward.square")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.accentText)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                    }
                }

                Button { showFeedback = true } label: {
                    Label("숫자가 맞지 않나요? 알려 주세요", systemImage: "exclamationmark.bubble")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accentText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardStyle()
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, Theme.gutter).padding(.vertical, 16)
        }
        .scrollIndicators(.hidden)
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("계산 근거")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showFeedback) {
            NavigationStack {
                // 보내기 전에 사용자에게 그대로 보이는 줄들 — 나라 · 기준 연도 · 세전 · 계산된 세후만 싣는다.
                LeeoFeedbackView<FireTrackerSpec>(initialType: .bug, extraInfo: country.reportLines(b))
            }
        }
    }

    private func row(_ label: String, _ value: String, tint: Color = Theme.textPrimary, bold: Bool = false) -> some View {
        AdaptiveRow {
            Text(label)
                .font(.subheadline.weight(bold ? .semibold : .regular))
                .foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
        } trailing: {
            Text(value)
                .font(.system(.subheadline, design: .rounded).weight(bold ? .bold : .regular))
                .foregroundStyle(tint)
        }
    }
}
