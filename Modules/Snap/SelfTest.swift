import EppKit
import Foundation

/// `Epp --self-test`가 돌리는 창 정리 점검. 실제 창은 옮기지 않고 자리 계산만 본다.
@MainActor
enum SnapSelfTest {
    private static var failures = 0

    private static func expect(_ condition: Bool, _ name: String) {
        print(condition ? "  ✓ \(name)" : "  ✗ \(name)")
        if !condition { failures += 1 }
    }

    static func run() -> Bool {
        failures = 0
        print("번역")
        expect(Localization.english["왼쪽 반"] != nil, "영어 사전 읽기")
        expect(Localization.duplicateKeys.isEmpty, "사전에 같은 키 없음 \(Localization.duplicateKeys)")

        // 메뉴바 25pt 아래, 폭 1500 · 높이 900인 화면
        let area = CGRect(x: 0, y: 25, width: 1500, height: 900)
        print("반 · ⅓ · ⅔")
        let left = SnapLayout.target(.leftHalf, current: nil, area: area, cycles: true)
        expect(left == CGRect(x: 0, y: 25, width: 750, height: 900), "왼쪽 반")
        let leftThird = SnapLayout.target(.leftHalf, current: left, area: area, cycles: true)
        expect(leftThird == CGRect(x: 0, y: 25, width: 500, height: 900), "다시 누르면 ⅓")
        let leftTwo = SnapLayout.target(.leftHalf, current: leftThird, area: area, cycles: true)
        expect(leftTwo == CGRect(x: 0, y: 25, width: 1000, height: 900), "또 누르면 ⅔")
        expect(SnapLayout.target(.leftHalf, current: leftTwo, area: area, cycles: true) == left, "또 누르면 다시 반")
        expect(SnapLayout.target(.leftHalf, current: left, area: area, cycles: false) == left, "돌리기를 끄면 반 그대로")
        let right = SnapLayout.target(.rightHalf, current: CGRect(x: 100, y: 100, width: 400, height: 300), area: area, cycles: true)
        expect(right == CGRect(x: 750, y: 25, width: 750, height: 900), "오른쪽 반")
        expect(SnapLayout.target(.rightHalf, current: right, area: area, cycles: true) == CGRect(x: 1000, y: 25, width: 500, height: 900),
               "오른쪽도 다시 누르면 ⅓")
        // 터미널처럼 폭이 조금 모자라게 맞춰진 창도 그 자리로 본다.
        let snug = CGRect(x: 0, y: 25, width: 742, height: 896)
        expect(SnapLayout.target(.leftHalf, current: snug, area: area, cycles: true).width == 500, "폭이 조금 달라도 반으로 알아봄")
        expect(SnapLayout.target(.leftHalf, current: right, area: area, cycles: true) == left, "오른쪽에 있던 창은 왼쪽 반부터")

        print("3등분")
        expect(SnapLayout.target(.leftThird, current: nil, area: area, cycles: true) == CGRect(x: 0, y: 25, width: 500, height: 900), "왼쪽 ⅓")
        expect(SnapLayout.target(.centerThird, current: nil, area: area, cycles: true) == CGRect(x: 500, y: 25, width: 500, height: 900), "가운데 ⅓")
        let odd = CGRect(x: 0, y: 0, width: 1001, height: 500)
        let r = SnapLayout.target(.rightThird, current: nil, area: odd, cycles: true)
        expect(r.maxX == odd.maxX && r.minX == 668, "나누어떨어지지 않아도 오른쪽 ⅓은 끝까지")

        print("다른 화면으로")
        let wide = CGRect(x: 1500, y: 0, width: 3000, height: 1800)
        expect(SnapLayout.move(left, from: area, to: wide) == CGRect(x: 1500, y: 0, width: 1500, height: 1800), "반은 넘어가도 반")
        let big = CGRect(x: -200, y: 25, width: 2000, height: 900)
        let moved = SnapLayout.move(big, from: area, to: CGRect(x: 1500, y: 0, width: 800, height: 600))
        expect(moved.width <= 800 && moved.minX >= 1500 && moved.maxX <= 2300, "큰 창은 줄이고 화면 안에")
        let areas = [CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: -100, y: 0, width: 100, height: 100), CGRect(x: 100, y: 0, width: 100, height: 100)]
        expect(SnapLayout.neighbor(of: 0, in: areas, forward: true) == 2, "다음은 오른쪽 화면")
        expect(SnapLayout.neighbor(of: 0, in: areas, forward: false) == 1, "이전은 왼쪽 화면")
        expect(SnapLayout.neighbor(of: 2, in: areas, forward: true) == 1, "오른쪽 끝에서 다음은 왼쪽 끝으로")
        expect(SnapLayout.neighbor(of: 0, in: [areas[0]], forward: true) == nil, "화면이 하나면 없음")

        print("설정")
        let suite = "epp-snap-selftest-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SnapSettings(defaults: defaults)
        expect(settings.combo(for: .leftHalf)?.displayText == "⌥⌘←" && settings.combo(for: .nextDisplay)?.displayText == "⌃⌥⌘→",
               "기본 단축키 ⌥⌘← · ⌃⌥⌘→")
        expect(Set(SnapAction.allCases.compactMap { settings.combo(for: $0) }.map(\.displayText)).count == SnapAction.allCases.count,
               "기본 단축키끼리 겹치지 않음")
        settings.setCombo(nil, for: .centerThird)
        settings.setCombo(SnapAction.rightThird.defaultCombo, for: .leftThird)
        let again = SnapSettings(defaults: defaults)
        expect(again.combo(for: .centerThird) == nil, "지운 단축키는 없음으로 저장")
        expect(again.owner(of: SnapAction.rightThird.defaultCombo, except: .rightThird) == .leftThird, "같은 키를 쓰는 동작 찾기")
        return failures == 0
    }
}
