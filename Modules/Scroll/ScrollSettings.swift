import Foundation
import EppKit

/// 스크롤 방향. Mac식은 "자연스러운 스크롤"(손가락을 움직인 쪽으로 내용이 따라 움직임), Windows식은 그 반대.
enum ScrollStyle: String, CaseIterable, Identifiable {
    case mac, windows
    var id: String { rawValue }
    var title: String { self == .mac ? L("Mac식 (자연스러운)") : L("Windows식") }
}

/// 어디서 온 스크롤인지. 마우스 휠은 한 칸씩 끊겨서 오고, 트랙패드·매직 마우스는 매끄럽게 온다.
enum ScrollSource {
    case wheel, smooth
    var title: String { self == .wheel ? L("마우스 휠") : L("트랙패드 · 매직 마우스") }
}

/// 스크롤 설정. 이 기능의 UserDefaults(`context.defaults`)에 저장한다.
@MainActor
final class ScrollSettings: ObservableObject {
    private let defaults: UserDefaults

    @Published var wheelStyle: ScrollStyle { didSet { save(wheelStyle.rawValue, "wheelStyle"); chosen = true } }
    /// 휠 한 칸에 움직일 줄 수. 0이면 macOS 그대로(빨리 돌리면 더 많이 움직인다).
    @Published var wheelLines: Int { didSet { save(wheelLines, "wheelLines"); chosen = true } }
    @Published var smoothStyle: ScrollStyle { didSet { save(smoothStyle.rawValue, "smoothStyle"); chosen = true } }
    /// 설정을 한 번이라도 바꿨는지(시작하기 단계).
    @Published var chosen: Bool { didSet { if chosen != oldValue { save(chosen, "chosen") } } }

    /// 마지막으로 알아본 스크롤(저장하지 않는다). 설정에서 "지금 굴린 것"을 보여 준다.
    @Published var lastSource: ScrollSource?
    /// macOS 설정의 "자연스러운 스크롤"이 켜져 있는지.
    @Published var systemNatural = ScrollSettings.readSystemNatural()

    static let lineChoices = Array(0...10)

    init(defaults: UserDefaults) {
        self.defaults = defaults
        wheelStyle = ScrollStyle(rawValue: defaults.string(forKey: "wheelStyle") ?? "") ?? .windows
        wheelLines = min(max(defaults.integer(forKey: "wheelLines"), 0), 10)
        smoothStyle = ScrollStyle(rawValue: defaults.string(forKey: "smoothStyle") ?? "") ?? .mac
        chosen = defaults.bool(forKey: "chosen")
    }

    private func save(_ value: Any, _ key: String) { defaults.set(value, forKey: key) }

    var rule: ScrollRule { ScrollRule(wheelStyle: wheelStyle, wheelLines: wheelLines, smoothStyle: smoothStyle) }

    func refreshSystem() {
        let value = Self.readSystemNatural()
        if value != systemNatural { systemNatural = value }
    }

    /// macOS 설정 → 마우스/트랙패드 → 자연스러운 스크롤. 한 번도 바꾸지 않았으면 값이 없고 켜진 상태다.
    nonisolated static func readSystemNatural() -> Bool {
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return (CFPreferencesCopyAppValue("com.apple.swipescrolldirection" as CFString, kCFPreferencesAnyApplication) as? Bool) ?? true
    }
}

/// 스크롤 신호를 바꾸는 규칙(설정의 사본). 신호 처리기는 메인 스레드에서 이것만 본다.
struct ScrollRule: Equatable {
    var wheelStyle: ScrollStyle
    var wheelLines: Int
    var smoothStyle: ScrollStyle
}

/// 스크롤 신호 하나의 움직임 값. 앱마다 읽는 칸이 달라서 세 가지를 같이 고친다.
/// line: 줄 수, fixed: 줄 수(소수), point: 화면 점. 1은 위아래, 2는 좌우.
struct ScrollDeltas: Equatable {
    var line1: Int64 = 0, line2: Int64 = 0
    var fixed1: Double = 0, fixed2: Double = 0
    var point1: Int64 = 0, point2: Int64 = 0
}

enum ScrollRewriter {
    /// 한 줄 = 10점(macOS가 줄 단위 신호를 만들 때 쓰는 값).
    static let pointsPerLine: Int64 = 10

    /// 규칙대로 바꾼 값. 바꿀 것이 없으면 nil.
    /// - systemNatural: macOS의 자연스러운 스크롤이 켜져 있는지. 들어온 값은 이미 그 설정대로 돌려져 있다.
    static func rewrite(_ input: ScrollDeltas, source: ScrollSource, rule: ScrollRule, systemNatural: Bool) -> ScrollDeltas? {
        var d = input
        var changed = false
        if source == .wheel, rule.wheelLines > 0 {
            let n = Int64(rule.wheelLines)
            if let s = sign(d.fixed1, d.point1, d.line1) {
                d.line1 = s * n; d.fixed1 = Double(s * n); d.point1 = s * n * pointsPerLine
                changed = true
            }
            if let s = sign(d.fixed2, d.point2, d.line2) {
                d.line2 = s * n; d.fixed2 = Double(s * n); d.point2 = s * n * pointsPerLine
                changed = true
            }
        }
        let want = source == .wheel ? rule.wheelStyle : rule.smoothStyle
        if (want == .mac) != systemNatural {
            d.line1 = -d.line1; d.line2 = -d.line2
            d.fixed1 = -d.fixed1; d.fixed2 = -d.fixed2
            d.point1 = -d.point1; d.point2 = -d.point2
            changed = true
        }
        return changed && d != input ? d : nil
    }

    /// 움직인 방향(+1 / -1). 움직임이 없으면 nil.
    private static func sign(_ fixed: Double, _ point: Int64, _ line: Int64) -> Int64? {
        if fixed != 0 { return fixed > 0 ? 1 : -1 }
        if point != 0 { return point > 0 ? 1 : -1 }
        if line != 0 { return line > 0 ? 1 : -1 }
        return nil
    }
}
