import SwiftUI

/// 누른 버튼 바로 위에 뜨는 확인 창. 위쪽 공간이 모자랄 때만 아래에 뜬다.
struct AskPopover: ViewModifier {
    let title: String
    let detail: String?
    let confirm: String
    @Binding var isPresented: Bool
    let action: () -> Void

    @State private var frame = CGRect.zero
    @State private var confirmed = false
    /// 확인 창이 차지하는 높이. 글자를 키우면 같이 커진다.
    @ScaledMetric private var need: CGFloat = 190

    /// 위에 둘 자리가 있으면 위, 없으면 더 넓은 쪽.
    nonisolated static func opensAbove(button: CGRect, screen: CGRect, need: CGFloat) -> Bool {
        let above = button.minY - screen.minY
        return above >= need || above >= screen.maxY - button.maxY
    }

    private var screen: CGRect {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard let window else { return UIScreen.main.bounds }
        return window.bounds.inset(by: window.safeAreaInsets)
    }

    /// 양옆을 화면에 맞춘다. 줄에서 뜨면 흰 칸 너비, 작은 단추에서 뜨면 아래 단추 줄 너비다.
    private var width: CGFloat { screen.width - (frame.width > 200 ? 40 : 20) }

    private var above: Bool {
        #if DEBUG
        // 화면 테스트에서 위쪽 공간이 모자란 경우를 만든다.
        if ProcessInfo.processInfo.arguments.contains("-no-room-above") { return false }
        #endif
        return Self.opensAbove(button: frame, screen: screen, need: need)
    }

    func body(content: Content) -> some View {
        // 여기서 읽어 두어야 버튼 자리를 잰 뒤에 너비도 다시 계산한다.
        let width = width
        return content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            // 창의 어느 쪽에 꼬리가 달리는지다. 꼬리가 아래에 있어야 창이 버튼 위에 뜬다.
            .popover(isPresented: $isPresented, attachmentAnchor: .rect(.bounds),
                     arrowEdge: above ? .bottom : .top) {
                VStack(spacing: 12) {
                    Text(title).font(.headline).multilineTextAlignment(.center)
                    if let detail {
                        Text(detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    Button(role: .destructive) {
                        confirmed = true
                        isPresented = false
                    } label: { Text(confirm).fontWeight(.semibold).frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large).tint(.red)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(16).frame(width: width)
                .presentationCompactAdaptation(.popover)
                // 창이 닫힌 뒤에 실행해야 이어서 뜨는 안내나 화면 닫기가 묻히지 않는다.
                .onDisappear {
                    guard confirmed else { return }
                    confirmed = false
                    action()
                }
            }
    }
}

/// 줄 가운데에 놓는 지우기 버튼. 줄 전체를 차지해서 말풍선 꼬리가 글자를 가리킨다.
struct DeleteRow: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(role: .destructive, action: action) { Text(title).frame(maxWidth: .infinity) }
    }
}

extension View {
    func ask(_ title: String, detail: String? = nil, confirm: String = "지우기", isPresented: Binding<Bool>,
             action: @escaping () -> Void) -> some View {
        modifier(AskPopover(title: title, detail: detail, confirm: confirm, isPresented: isPresented, action: action))
    }
}
