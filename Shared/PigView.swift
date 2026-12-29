import SwiftUI

enum PigMood: String, Codable, Hashable {
    case happy, wow, nervous, sad

    /// 남은 돈에 맞는 표정. 쓸 돈을 아직 정하지 않았으면 웃는다.
    static func forMoney(remaining: Int, total: Int) -> PigMood {
        if remaining < 0 { return .sad }
        if total <= 0 { return .happy }
        return Double(remaining) / Double(total) <= 0.15 ? .nervous : .happy
    }
}

/// 동전이 지금 어디 있는지.
enum CoinPlace: String, Codable, Hashable {
    case inside, above, gone
}

func moneyLevel(remaining: Int, total: Int) -> Double {
    total > 0 ? min(1, max(0, Double(remaining) / Double(total))) : 0
}

/// 돼지 저금통. 가로세로 200칸에 그린 뒤 원하는 크기로 줄인다.
/// 값이 바뀌면 동전, 몸, 돈 높이가 다음 모습으로 한 번 움직인다.
struct PigView: View {
    var size: CGFloat
    var level: Double
    var mood: PigMood
    var coin = CoinPlace.inside
    /// 자리가 좁으면 동전이 조금만 튀어나온다.
    var tight = false
    /// 색을 쓸 수 없는 위젯에서는 선으로 그린다.
    var lineArt = false

    private static let pink = Color(red: 0.96, green: 0.545, blue: 0.643)
    private static let skin = Color(red: 1, green: 0.776, blue: 0.827)
    private static let dark = Color(red: 0.659, green: 0.271, blue: 0.373)
    private static let gold = Color(red: 1, green: 0.831, blue: 0.369)
    private static let goldLine = Color(red: 0.941, green: 0.706, blue: 0.161)
    private static let cheek = Color(red: 1, green: 0.498, blue: 0.608)

    var body: some View {
        ZStack {
            coinView
            pig
                .scaleEffect(x: coin == .above ? 1.06 : 1, y: coin == .above ? 0.91 : 1,
                             anchor: UnitPoint(x: 0.5, y: 0.925))
                .animation(.spring(duration: 0.35, bounce: 0.4), value: coin)
        }
        .frame(width: 200, height: 200)
        .scaleEffect(size / 200)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    // MARK: 동전

    private var coinOffset: CGSize {
        switch coin {
        case .inside: CGSize(width: 0, height: 38)
        case .above: CGSize(width: 6, height: tight ? -12 : -21)
        case .gone: tight ? CGSize(width: 30, height: -16) : CGSize(width: 112, height: 6)
        }
    }

    private var coinView: some View {
        ZStack {
            Circle().fill(Color(red: 1, green: 0.788, blue: 0.2))
            Circle().strokeBorder(Color(red: 0.851, green: 0.604, blue: 0.071), lineWidth: 3)
            Text("₩").font(.system(size: 19, weight: .heavy)).foregroundStyle(Color(red: 0.6, green: 0.4, blue: 0))
        }
        .frame(width: 36, height: 36)
        .rotationEffect(.degrees(coin == .gone ? 200 : coin == .above ? 18 : 0))
        // 나올 때는 바로 또렷하게, 날아갈 때는 끝에 가서 사라진다.
        .opacity(coin == .above ? 1 : 0)
        .animation(coin == .above ? .easeOut(duration: 0.12) : .easeIn(duration: 1), value: coin)
        .position(x: 100, y: 30)
        .offset(coinOffset)
        .animation(.easeOut(duration: coin == .above ? 0.4 : 1), value: coin)
    }

    // MARK: 몸

    private var pig: some View {
        ZStack {
            if lineArt {
                Self.ears.stroke(.primary, lineWidth: 6)
                Self.feet.fill(.primary)
                money.opacity(0.35)
                Self.belly.stroke(.primary, lineWidth: 8)
            } else {
                Self.ears.fill(Self.pink)
                Self.feet.fill(Self.pink)
                Self.belly.fill(Self.skin)
                money
                Self.belly.stroke(Self.pink, lineWidth: 5)
                Self.cheeks.fill(Self.cheek.opacity(0.8))
                Self.shine.stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 7, lineCap: .round))
            }
            Self.slot.fill(lineArt ? Color.primary : Self.dark)
            Self.nose.fill(lineArt ? Color.primary.opacity(0.35) : Self.pink)
            Self.nostrils.fill(lineArt ? Color.primary : Self.dark)
            PigFace(mood: coin == .above ? .wow : mood, lineArt: lineArt)
        }
    }

    private var money: some View {
        ZStack {
            Self.wave(closed: true).fill(Self.gold)
            Self.wave(closed: false).stroke(Self.goldLine, lineWidth: 4)
            Self.coins.fill(Color(red: 1, green: 0.898, blue: 0.604))
            Self.coins.stroke(Self.goldLine, lineWidth: 2)
        }
        .frame(width: 200, height: 200)
        .offset(y: level > 0 ? 172 - level * 112 : 200)
        .animation(.easeInOut(duration: 1.1), value: level)
        .clipShape(Self.belly)
    }

    // MARK: 모양

    private static let belly = Path { p in
        p.move(to: CGPoint(x: 100, y: 42))
        p.addCurve(to: CGPoint(x: 176, y: 114), control1: CGPoint(x: 150, y: 42), control2: CGPoint(x: 176, y: 74))
        p.addCurve(to: CGPoint(x: 100, y: 180), control1: CGPoint(x: 176, y: 158), control2: CGPoint(x: 146, y: 180))
        p.addCurve(to: CGPoint(x: 24, y: 114), control1: CGPoint(x: 54, y: 180), control2: CGPoint(x: 24, y: 158))
        p.addCurve(to: CGPoint(x: 100, y: 42), control1: CGPoint(x: 24, y: 74), control2: CGPoint(x: 50, y: 42))
        p.closeSubpath()
    }

    private static let ears = Path { p in
        p.move(to: CGPoint(x: 46, y: 68))
        p.addQuadCurve(to: CGPoint(x: 52, y: 36), control: CGPoint(x: 34, y: 34))
        p.addQuadCurve(to: CGPoint(x: 82, y: 56), control: CGPoint(x: 74, y: 40))
        p.closeSubpath()
        p.move(to: CGPoint(x: 154, y: 68))
        p.addQuadCurve(to: CGPoint(x: 148, y: 36), control: CGPoint(x: 166, y: 34))
        p.addQuadCurve(to: CGPoint(x: 118, y: 56), control: CGPoint(x: 126, y: 40))
        p.closeSubpath()
    }

    private static let feet = Path { p in
        for x in [58.0, 115.0] {
            p.addRoundedRect(in: CGRect(x: x, y: 168, width: 27, height: 22), cornerSize: CGSize(width: 10, height: 10))
        }
    }

    private static let slot = Path(roundedRect: CGRect(x: 76, y: 47, width: 48, height: 9), cornerRadius: 4.5)
    private static let nose = Path(ellipseIn: CGRect(x: 76, y: 97, width: 48, height: 34))
    private static let nostrils = Path { p in
        for x in [87.0, 105.0] { p.addEllipse(in: CGRect(x: x, y: 107.5, width: 8, height: 13)) }
    }
    private static let cheeks = Path { p in
        for x in [35.0, 147.0] { p.addEllipse(in: CGRect(x: x, y: 113.5, width: 18, height: 11)) }
    }
    private static let shine = Path { p in
        p.move(to: CGPoint(x: 52, y: 66))
        p.addQuadCurve(to: CGPoint(x: 35, y: 92), control: CGPoint(x: 39, y: 76))
    }
    private static let coins = Path { p in
        for (x, y) in [(45.0, 26.0), (158, 30), (78, 62), (124, 66), (42, 74), (160, 80)] {
            p.addEllipse(in: CGRect(x: x - 8, y: y - 8, width: 16, height: 16))
        }
    }

    private static func wave(closed: Bool) -> Path {
        Path { p in
            p.move(to: .zero)
            for i in 0..<8 {
                let x = CGFloat(i) * 25
                p.addQuadCurve(to: CGPoint(x: x + 25, y: 0),
                               control: CGPoint(x: x + 12.5, y: i.isMultiple(of: 2) ? -9 : 9))
            }
            guard closed else { return }
            p.addLine(to: CGPoint(x: 200, y: 190))
            p.addLine(to: CGPoint(x: 0, y: 190))
            p.closeSubpath()
        }
    }
}

private struct PigFace: View {
    var mood: PigMood
    var lineArt: Bool

    private var ink: Color { lineArt ? .primary : Color(red: 0.227, green: 0.165, blue: 0.145) }
    private let water = Color(red: 0.353, green: 0.784, blue: 0.98)

    var body: some View {
        ZStack {
            if mood == .wow || mood == .nervous {
                Self.dots(radius: 13, y: 94).fill(lineArt ? Color.clear : .white)
                Self.dots(radius: 13, y: 94).stroke(ink, lineWidth: 2.5)
                Self.dots(radius: 5, y: 92).fill(ink)
            } else {
                Self.eyes.fill(ink)
                if !lineArt { Self.dots(radius: 3.3, y: 92, shift: 3).fill(.white) }
            }
            if mood == .nervous || mood == .sad { Self.brows.stroke(ink, style: line) }
            switch mood {
            case .happy: Self.smile.stroke(ink, style: line)
            case .wow: Path(ellipseIn: CGRect(x: 94, y: 133, width: 12, height: 16)).fill(ink)
            case .nervous:
                Self.wobble.stroke(ink, style: line)
                Self.sweat.fill(water)
            case .sad:
                Self.frown.stroke(ink, style: line)
                Self.tears.fill(water)
            }
        }
        .frame(width: 200, height: 200)
    }

    private var line: StrokeStyle { StrokeStyle(lineWidth: lineArt ? 5 : 3.5, lineCap: .round) }

    private static func dots(radius r: CGFloat, y: CGFloat, shift: CGFloat = 0) -> Path {
        Path { p in
            for x in [64.0 + shift, 136.0 + shift] {
                p.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
        }
    }

    private static let eyes = Path { p in
        for x in [55.0, 127.0] { p.addEllipse(in: CGRect(x: x, y: 85.5, width: 18, height: 21)) }
    }
    private static let brows = Path { p in
        p.move(to: CGPoint(x: 54, y: 80)); p.addLine(to: CGPoint(x: 69, y: 73))
        p.move(to: CGPoint(x: 146, y: 80)); p.addLine(to: CGPoint(x: 131, y: 73))
    }
    private static let smile = Path { p in
        p.move(to: CGPoint(x: 91, y: 136))
        p.addQuadCurve(to: CGPoint(x: 100, y: 136), control: CGPoint(x: 95.5, y: 144))
        p.addQuadCurve(to: CGPoint(x: 109, y: 136), control: CGPoint(x: 104.5, y: 144))
    }
    private static let wobble = Path { p in
        p.move(to: CGPoint(x: 90, y: 140))
        p.addQuadCurve(to: CGPoint(x: 96.6, y: 140), control: CGPoint(x: 93.3, y: 134))
        p.addQuadCurve(to: CGPoint(x: 103.2, y: 140), control: CGPoint(x: 99.9, y: 146))
        p.addQuadCurve(to: CGPoint(x: 109.8, y: 140), control: CGPoint(x: 106.5, y: 134))
    }
    private static let frown = Path { p in
        p.move(to: CGPoint(x: 92, y: 143))
        p.addQuadCurve(to: CGPoint(x: 108, y: 143), control: CGPoint(x: 100, y: 134))
    }
    private static let sweat = Path { p in
        p.move(to: CGPoint(x: 167, y: 60))
        p.addQuadCurve(to: CGPoint(x: 167, y: 80), control: CGPoint(x: 178, y: 75))
        p.addQuadCurve(to: CGPoint(x: 167, y: 60), control: CGPoint(x: 156, y: 75))
    }
    private static let tears = Path { p in
        for x in [60.0, 140.0] {
            p.move(to: CGPoint(x: x, y: 109))
            p.addQuadCurve(to: CGPoint(x: x, y: 124), control: CGPoint(x: x + 8, y: 120))
            p.addQuadCurve(to: CGPoint(x: x, y: 109), control: CGPoint(x: x - 8, y: 120))
        }
    }
}
