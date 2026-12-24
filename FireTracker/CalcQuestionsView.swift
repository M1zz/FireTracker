import SwiftUI
import LeeoKit

// 계산 탭 — 질문으로 계산기 고르기.
//
// 계산기 이름만 늘어놓으면 무엇을 눌러야 할지 모른다.
// 그래서 계산 탭은 "이게 궁금하신가요?" 목록으로 시작하고, 질문을 누르면 그 답을 내는 계산기가 열린다.

typealias SimMode = SimulatorView.SimMode

extension SimulatorView.SimMode {
    /// 이 계산기가 답하는 질문 — 사용자가 실제로 헷갈려 하는 말로.
    var question: String {
        switch self {
        case .lifecycle:    return String(localized: "지금처럼 모으면 은퇴 후 몇 살까지 버틸 수 있을지 궁금하신가요?")
        case .invest:       return String(localized: "지금 자산이 10년 뒤에 얼마가 될지 궁금하신가요?")
        case .debtVsInvest: return String(localized: "빚을 먼저 갚는 게 나을지, 투자하는 게 나을지 헷갈리시나요?")
        case .loan:         return String(localized: "대출을 받으면 매달 얼마씩 갚아야 하는지 궁금하신가요?")
        case .savings:      return String(localized: "예금이나 적금 만기에 실제로 얼마를 받는지 궁금하신가요?")
        case .power:        return String(localized: "가진 돈이 가만히 있어도 한 달에 얼마를 벌 수 있는지 궁금하신가요?")
        case .wage:         return String(localized: "월급은 올랐는데 왜 살림은 그대로인지 궁금하신가요?")
        case .time:         return String(localized: "돈을 써서 시간을 사는 게 이득인지 헷갈리시나요?")
        case .ruler:        return String(localized: "내 자산이 물가나 금값보다 정말 더 오른 건지 헷갈리시나요?")
        }
    }

    /// 지금 통화에서 쓸 수 있는 계산기. 잣대는 한국 물가와 원화 환율로 재므로 원화일 때만.
    static var available: [SimulatorView.SimMode] {
        Currency.koreanRules ? allCases : allCases.filter { $0 != .ruler }
    }

    /// 칩 이름의 번역된 글자 — 문장 안에 넣을 때 쓴다.
    var titleText: String { String(localized: String.LocalizationValue(rawValue)) }
}
