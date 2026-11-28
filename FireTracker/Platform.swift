import SwiftUI

// 아이폰 · 아이패드 · 비전 · 맥이 같은 화면 코드를 쓴다.
// 맥에 없는 터치 화면용 수식어(숫자 키패드 · 내비게이션 막대)는 여기서 받아 넘긴다 —
// 맥은 하드웨어 키보드와 창 제목줄이 그 역할을 하므로, 화면마다 #if 를 흩지 않는다.

/// 입력 중인 칸에서 키보드를 내린다(맥은 칸의 포커스를 푼다).
@MainActor
func dismissKeyboard() {
    #if os(macOS)
    NSApp.keyWindow?.makeFirstResponder(nil)
    #else
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    #endif
}

#if os(macOS)
enum TouchKeyboard { case numberPad, decimalPad, numbersAndPunctuation, asciiCapable }
enum TouchAutocapitalization { case never, characters }
enum TouchTitleDisplayMode { case inline }
enum TouchBar { case navigationBar }

extension View {
    func keyboardType(_ type: TouchKeyboard) -> some View { self }
    func textInputAutocapitalization(_ style: TouchAutocapitalization) -> some View { self }
    func navigationBarTitleDisplayMode(_ mode: TouchTitleDisplayMode) -> some View { self }
    /// 아이폰에서 내비게이션 막대를 숨기거나 되살리는 줄. 맥은 창 제목줄을 그대로 둔다.
    func toolbar(_ visibility: Visibility, for bar: TouchBar) -> some View { self }
}

extension View {
    /// 맥에는 구독 관리 시트가 없다 — App Store 의 구독 관리 페이지를 연다.
    func manageSubscriptionsSheet(isPresented: Binding<Bool>) -> some View {
        onChange(of: isPresented.wrappedValue) { _, shown in
            guard shown else { return }
            isPresented.wrappedValue = false
            NSWorkspace.shared.open(URL(string: "https://apps.apple.com/account/subscriptions")!)
        }
    }
}

extension ToolbarItemPlacement {
    static var topBarTrailing: ToolbarItemPlacement { .primaryAction }
}
#endif
