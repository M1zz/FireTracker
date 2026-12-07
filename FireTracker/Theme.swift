import SwiftUI

// A color that resolves to a different hex in light vs dark mode, so the whole
// app follows the system appearance.
// lightHigh 를 주면 '대비 증가'를 켠 밝은 화면에서 그 값을 쓴다(본문 대비 4.5:1 이상).
extension Color {
    init(light: String, dark: String, lightHigh: String? = nil) {
        #if os(macOS)
        self = Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let isHigh = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            return NSColor(Color(hexCode: isDark ? dark : (isHigh ? lightHigh ?? light : light)))
        })
        #else
        self = Color(uiColor: UIColor { trait in
            let isDark = trait.userInterfaceStyle == .dark
            let isHigh = trait.accessibilityContrast == .high
            return UIColor(Color(hexCode: isDark ? dark : (isHigh ? lightHigh ?? light : light)))
        })
        #endif
    }
}

// Centralized visual language. Toplify 를 본뜬 중립 팔레트 — 밝으면 옅은 회색 바탕에
// 흰 카드, 어두우면 검정 바탕에 짙은 회색 카드. 색은 브랜드 골드와 좋음(초록)·나쁨(빨강)만.
enum Theme {
    static let bg          = Color(light: "F2F2F5", dark: "000000")
    static let surface     = Color(light: "FFFFFF", dark: "1C1C1E")
    static let surfaceHigh = Color(light: "EDEDF0", dark: "2C2C2E")
    // Same gold in both modes so black-on-accent buttons stay legible.
    static let accent      = Color(hexCode: "E8A33D")
    // 글자·아이콘으로 쓰는 골드. 밝은 화면에서 골드 글자는 대비가 낮아(2:1)
    // 짙은 호박색을 쓴다(흰 카드 5.9:1, 회색 바탕 5.3:1). '대비 증가'면 더 짙게(흰 카드 8.1:1).
    // 면(버튼 바탕)은 그대로 accent.
    static let accentText  = Color(light: "8A5A00", dark: "E8A33D", lightHigh: "6E4800")
    static let accentSoft  = accent.opacity(0.15)
    static let positive    = Color(light: "1FA05A", dark: "34C759", lightHigh: "13753F")
    static let negative    = Color(light: "E5484D", dark: "FF6B6B", lightHigh: "B42318")
    // 금액 변화 방향(한국식): 오르면 붉은색, 내리면 푸른색.
    // 색만으로 말하지 않는다 — 금액 앞에 ▲▼·+− 를 함께 붙인다.
    static let rise        = Color(light: "D6493B", dark: "EF5350", lightHigh: "B0302A")
    static let fall        = Color(light: "2F6FE0", dark: "4C8DFF", lightHigh: "2559C4")
    static let textPrimary = Color(light: "111113", dark: "FFFFFF")
    static let textSecond  = Color(light: "6E6E73", dark: "98989F", lightHigh: "5A5A5F")
    static let hairline    = Color(light: "111113", dark: "FFFFFF").opacity(0.08)

    // 화면 좌우 여백 — 카드가 화면 폭을 거의 다 쓰게 좁게 둔다.
    static let gutter: CGFloat = 12
    static let cardRadius: CGFloat = 24

    #if canImport(UIKit)
    // Dynamic UIColors for UIKit appearance proxies (nav/tab bars).
    static let surfaceUI = UIColor { trait in
        UIColor(Color(hexCode: trait.userInterfaceStyle == .dark ? "1C1C1E" : "FFFFFF"))
    }
    static let bgUI = UIColor { trait in
        UIColor(Color(hexCode: trait.userInterfaceStyle == .dark ? "000000" : "F2F2F5"))
    }
    #endif
}

extension View {
    // Card container used throughout the app.
    func cardStyle() -> some View {
        self
            .padding(18)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 0.5)
            )
            // 밝은 화면에선 테두리 대신 옅은 그림자로 카드를 띄운다(어두우면 거의 안 보임).
            .shadow(color: .black.opacity(0.04), radius: 12, y: 4)
    }

    // 숫자 하나를 담는 작은 타일 — 카드보다 여백만 줄였다.
    func tileStyle() -> some View {
        self
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.04), radius: 12, y: 4)
    }

    // Adds a "완료" button above the keyboard so number-pad fields (which have
    // no return key) can be dismissed, plus swipe-to-dismiss.
    @ViewBuilder
    func keyboardDismissable() -> some View {
        // visionOS 는 가상 키보드가 창 밖에 떠 있고 자기 닫기 단추가 있다 — 그대로 둔다.
        #if os(visionOS) || os(macOS)
        self
        #else
        self
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("완료") {
                        dismissKeyboard()
                    }
                }
            }
        #endif
    }

    // Bordered field container that signals "this is editable".
    func inputBox() -> some View {
        self
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Theme.surfaceHigh)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Theme.accent.opacity(0.35), lineWidth: 1)
            )
    }
}

// 한 줄 행(이름 … 금액·칩·버튼) — 한 줄에 들어가면 한 줄, 안 들어가면 뒤쪽을 다음 줄로 통째로 내린다.
// '…'로 자르지도, 단어 중간에서 쪼개지도 않게. 뒤쪽(trailing)은 언제나 한 덩어리로 둔다.
struct AdaptiveRow<Leading: View, Trailing: View>: View {
    var alignment: VerticalAlignment = .center
    var spacing: CGFloat = 8
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: alignment, spacing: spacing) {
                leading
                Spacer(minLength: spacing)
                trailing.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                leading.fixedSize(horizontal: false, vertical: true)
                // 내린 줄도 화면보다 길면(긴 요율 설명 등) 화면 밖으로 밀지 않고 줄을 바꾼다.
                trailing.fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - 햅틱 (visionOS 2 에는 sensoryFeedback 이 없다 — 빈 수정자로)

#if os(visionOS)
enum TapFeedback { case success, selection }
extension View {
    func tapFeedback<T: Equatable>(_ feedback: TapFeedback, trigger: T) -> some View { self }
    func tapFeedback<T: Equatable>(_ feedback: TapFeedback, trigger: T,
                                   condition: @escaping (T, T) -> Bool) -> some View { self }
}
#else
typealias TapFeedback = SensoryFeedback
extension View {
    func tapFeedback<T: Equatable>(_ feedback: TapFeedback, trigger: T) -> some View {
        sensoryFeedback(feedback, trigger: trigger)
    }
    func tapFeedback<T: Equatable>(_ feedback: TapFeedback, trigger: T,
                                   condition: @escaping (T, T) -> Bool) -> some View {
        sensoryFeedback(feedback, trigger: trigger, condition: condition)
    }
}
#endif

// 탭 맨 위 제목 바를 걷고 그 자리의 버튼을 내용 첫 줄에 둘 때 쓰는 모양.
// 제목은 탭바 이름과 같아 자리만 차지한다 — 버튼만 남겨 내용과 함께 스크롤한다.
extension View {
    func topActionChip() -> some View {
        self
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .frame(minWidth: 36, minHeight: 36)
            .background(Theme.surfaceHigh, in: Capsule())
            .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
            .foregroundStyle(Theme.textPrimary)
            .contentShape(Capsule())
    }
}
