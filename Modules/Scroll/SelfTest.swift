import EppKit
import Foundation

/// `Epp --self-test`가 돌리는 스크롤 점검. 실제 스크롤 신호는 만들지 않고 바꾸는 규칙만 본다.
@MainActor
enum ScrollSelfTest {
    private static var failures = 0

    private static func expect(_ condition: Bool, _ name: String) {
        print(condition ? "  ✓ \(name)" : "  ✗ \(name)")
        if !condition { failures += 1 }
    }

    static func run() -> Bool {
        failures = 0
        print("번역")
        expect(Localization.english["스크롤"] != nil, "영어 사전 읽기")
        expect(Localization.duplicateKeys.isEmpty, "사전에 같은 키 없음 \(Localization.duplicateKeys)")

        print("방향")
        // 휠 한 칸 아래(자연스러운 스크롤이 켜진 macOS에서는 값이 +로 온다)
        let notch = ScrollDeltas(line1: 1, fixed1: 1, point1: 10)
        let windows = ScrollRule(wheelStyle: .windows, wheelLines: 0, smoothStyle: .mac)
        let flipped = ScrollRewriter.rewrite(notch, source: .wheel, rule: windows, systemNatural: true)
        expect(flipped == ScrollDeltas(line1: -1, fixed1: -1, point1: -10), "자연스러운 켬 + 휠 Windows식 → 뒤집기")
        expect(ScrollRewriter.rewrite(notch, source: .wheel, rule: windows, systemNatural: false) == nil, "자연스러운 끔 + 휠 Windows식 → 그대로")
        let swipe = ScrollDeltas(line1: 0, line2: 2, fixed1: 0.3, fixed2: 2.5, point1: 3, point2: 25)
        expect(ScrollRewriter.rewrite(swipe, source: .smooth, rule: windows, systemNatural: true) == nil, "트랙패드 Mac식 → 그대로")
        let smoothWindows = ScrollRule(wheelStyle: .mac, wheelLines: 0, smoothStyle: .windows)
        expect(ScrollRewriter.rewrite(swipe, source: .smooth, rule: smoothWindows, systemNatural: true)
               == ScrollDeltas(line1: 0, line2: -2, fixed1: -0.3, fixed2: -2.5, point1: -3, point2: -25), "트랙패드 Windows식 → 위아래·좌우 뒤집기")
        expect(ScrollRewriter.rewrite(notch, source: .wheel, rule: smoothWindows, systemNatural: true) == nil, "휠 Mac식 → 그대로")
        expect(ScrollRewriter.rewrite(notch, source: .wheel, rule: smoothWindows, systemNatural: false)
               == ScrollDeltas(line1: -1, fixed1: -1, point1: -10), "자연스러운 끔 + 휠 Mac식 → 뒤집기")

        print("줄 수")
        let fast = ScrollDeltas(line1: -7, fixed1: -6.8, point1: -68)
        let three = ScrollRule(wheelStyle: .mac, wheelLines: 3, smoothStyle: .mac)
        expect(ScrollRewriter.rewrite(fast, source: .wheel, rule: three, systemNatural: true)
               == ScrollDeltas(line1: -3, fixed1: -3, point1: -30), "빨리 돌려도 한 칸에 3줄")
        let small = ScrollDeltas(line1: 0, fixed1: 0.1, point1: 1)
        expect(ScrollRewriter.rewrite(small, source: .wheel, rule: three, systemNatural: true)
               == ScrollDeltas(line1: 3, fixed1: 3, point1: 30), "조금만 움직인 칸도 3줄(방향 유지)")
        let threeWindows = ScrollRule(wheelStyle: .windows, wheelLines: 3, smoothStyle: .mac)
        expect(ScrollRewriter.rewrite(fast, source: .wheel, rule: threeWindows, systemNatural: true)
               == ScrollDeltas(line1: 3, fixed1: 3, point1: 30), "3줄 + 뒤집기")
        let sideways = ScrollDeltas(line2: 1, fixed2: 1, point2: 10)
        expect(ScrollRewriter.rewrite(sideways, source: .wheel, rule: three, systemNatural: true)
               == ScrollDeltas(line2: 3, fixed2: 3, point2: 30), "좌우(⇧+휠)도 3줄, 위아래는 0 그대로")
        expect(ScrollRewriter.rewrite(swipe, source: .smooth, rule: three, systemNatural: true) == nil, "트랙패드에는 줄 수를 쓰지 않음")
        expect(ScrollRewriter.rewrite(ScrollDeltas(), source: .wheel, rule: three, systemNatural: true) == nil, "움직임 없으면 그대로")

        print("설정")
        let suite = "epp-scroll-selftest-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ScrollSettings(defaults: defaults)
        expect(settings.wheelStyle == .windows && settings.wheelLines == 0 && settings.smoothStyle == .mac && !settings.chosen,
               "기본: 휠 Windows식 · macOS 그대로 · 트랙패드 Mac식")
        settings.wheelLines = 3
        settings.smoothStyle = .windows
        let again = ScrollSettings(defaults: defaults)
        expect(again.wheelLines == 3 && again.smoothStyle == .windows && again.chosen, "저장하고 다시 읽기")
        return failures == 0
    }
}
