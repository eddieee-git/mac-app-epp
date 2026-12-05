import EppKit
import Foundation

/// 창 정리 설정. 이 기능의 UserDefaults(`context.defaults`)에 저장한다.
@MainActor
final class SnapSettings: ObservableObject {
    private let defaults: UserDefaults

    /// 동작마다 고른 단축키. 키가 없으면 기본값, 값이 nil이면 사용자가 지운 것.
    @Published private(set) var hotKeys: [String: KeyCombo?] {
        didSet { defaults.set(try? JSONEncoder().encode(hotKeys), forKey: "hotKeys") }
    }
    /// 반을 다시 누르면 ⅓ · ⅔로 폭을 바꾼다.
    @Published var cycleHalves: Bool { didSet { defaults.set(cycleHalves, forKey: "cycleHalves") } }
    /// 단축키로 창을 한 번이라도 옮겼는지(시작하기 단계).
    @Published var usedOnce: Bool { didSet { if usedOnce != oldValue { defaults.set(usedOnce, forKey: "usedOnce") } } }
    /// 시스템에 등록하지 못한 동작
    @Published var failed: Set<SnapAction> = []

    init(defaults: UserDefaults) {
        self.defaults = defaults
        hotKeys = defaults.data(forKey: "hotKeys").flatMap { try? JSONDecoder().decode([String: KeyCombo?].self, from: $0) } ?? [:]
        cycleHalves = defaults.object(forKey: "cycleHalves") as? Bool ?? true
        usedOnce = defaults.bool(forKey: "usedOnce")
    }

    func combo(for action: SnapAction) -> KeyCombo? {
        if let entry = hotKeys[action.rawValue] { return entry }
        return action.defaultCombo
    }

    func setCombo(_ combo: KeyCombo?, for action: SnapAction) {
        hotKeys[action.rawValue] = .some(combo)
    }

    /// 같은 기능 안에서 이미 쓰는 키면 그 동작
    func owner(of combo: KeyCombo, except action: SnapAction) -> SnapAction? {
        SnapAction.allCases.first { $0 != action && self.combo(for: $0) == combo }
    }
}
