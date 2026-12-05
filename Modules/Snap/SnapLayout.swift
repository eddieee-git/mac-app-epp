import AppKit
import Carbon
import EppKit

/// 창을 보낼 자리. 모두 화면 높이를 꽉 채우고 가로만 나눈다.
enum SnapAction: String, CaseIterable, Identifiable {
    case leftHalf, rightHalf, leftThird, centerThird, rightThird, nextDisplay, previousDisplay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leftHalf: return L("왼쪽 반")
        case .rightHalf: return L("오른쪽 반")
        case .leftThird: return L("왼쪽 ⅓")
        case .centerThird: return L("가운데 ⅓")
        case .rightThird: return L("오른쪽 ⅓")
        case .nextDisplay: return L("다음 화면으로")
        case .previousDisplay: return L("이전 화면으로")
        }
    }

    var symbol: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.filled"
        case .rightHalf: return "rectangle.righthalf.filled"
        case .leftThird: return "rectangle.leadingthird.inset.filled"
        case .centerThird: return "rectangle.center.inset.filled"
        case .rightThird: return "rectangle.trailingthird.inset.filled"
        case .nextDisplay: return "arrow.right.to.line"
        case .previousDisplay: return "arrow.left.to.line"
        }
    }

    /// 기본 단축키(사용자가 정함): 반은 ⌥⌘← →, 화면 넘기기는 ⌃⌥⌘← →, 3등분은 ⌃⌥D F G.
    /// Epp의 다른 기본 키(⌃⌥E·V·C·T·X·M·H·B·숫자)와 겹치지 않는다. ⌥⌘← →는 브라우저 탭 넘기기와 겹친다(전역 단축키가 먼저 받는다).
    var defaultCombo: KeyCombo {
        let mods = UInt32(controlKey | optionKey)
        let half = UInt32(optionKey | cmdKey)
        let display = UInt32(controlKey | optionKey | cmdKey)
        switch self {
        case .leftHalf: return KeyCombo(keyCode: UInt32(kVK_LeftArrow), modifiers: half, key: "←")
        case .rightHalf: return KeyCombo(keyCode: UInt32(kVK_RightArrow), modifiers: half, key: "→")
        case .leftThird: return KeyCombo(keyCode: UInt32(kVK_ANSI_D), modifiers: mods, key: "D")
        case .centerThird: return KeyCombo(keyCode: UInt32(kVK_ANSI_F), modifiers: mods, key: "F")
        case .rightThird: return KeyCombo(keyCode: UInt32(kVK_ANSI_G), modifiers: mods, key: "G")
        case .nextDisplay: return KeyCombo(keyCode: UInt32(kVK_RightArrow), modifiers: display, key: "→")
        case .previousDisplay: return KeyCombo(keyCode: UInt32(kVK_LeftArrow), modifiers: display, key: "←")
        }
    }

    var movesDisplay: Bool { self == .nextDisplay || self == .previousDisplay }
}

/// 창 자리 계산. 좌표는 화면 왼쪽 위가 원점(손쉬운 사용 API와 같은 방향)이다. 실제 창은 건드리지 않아서 점검할 수 있다.
enum SnapLayout {
    /// 반을 다시 누르면 이 차례로 폭을 바꾼다: ½ → ⅓ → ⅔ → ½
    static let halfCycle: [CGFloat] = [1.0 / 2, 1.0 / 3, 2.0 / 3]

    /// 반쪽 자리. `fraction`은 화면 폭 중 차지할 몫.
    static func side(_ left: Bool, fraction: CGFloat, in area: CGRect) -> CGRect {
        let width = (area.width * fraction).rounded()
        return CGRect(x: left ? area.minX : area.maxX - width, y: area.minY, width: width, height: area.height)
    }

    /// 3등분 중 하나(0 왼쪽, 1 가운데, 2 오른쪽). 끝 칸은 남는 폭까지 채운다.
    static func third(_ index: Int, in area: CGRect) -> CGRect {
        let width = (area.width / 3).rounded()
        let x = area.minX + width * CGFloat(index)
        return CGRect(x: x, y: area.minY, width: index == 2 ? area.maxX - x : width, height: area.height)
    }

    /// 창이 이미 그 자리에 있는지. 터미널처럼 글자 칸에 맞춰 크기를 조금 줄이는 앱이 있어 폭은 넉넉히 본다.
    static func isAt(_ frame: CGRect, _ target: CGRect) -> Bool {
        abs(frame.minY - target.minY) <= 4
            && abs(frame.width - target.width) <= 20
            && (abs(frame.minX - target.minX) <= 4 || abs(frame.maxX - target.maxX) <= 4)
    }

    /// 보낼 자리. 반은 `cycles`가 켜져 있고 이미 그쪽에 붙어 있으면 다음 폭(½ → ⅓ → ⅔)으로.
    static func target(_ action: SnapAction, current: CGRect?, area: CGRect, cycles: Bool) -> CGRect {
        switch action {
        case .leftHalf, .rightHalf:
            let left = action == .leftHalf
            if cycles, let current,
               let index = halfCycle.indices.first(where: { isAt(current, side(left, fraction: halfCycle[$0], in: area)) }) {
                return side(left, fraction: halfCycle[(index + 1) % halfCycle.count], in: area)
            }
            return side(left, fraction: halfCycle[0], in: area)
        case .leftThird: return third(0, in: area)
        case .centerThird: return third(1, in: area)
        case .rightThird: return third(2, in: area)
        case .nextDisplay, .previousDisplay: return current ?? area
        }
    }

    /// 다른 화면으로 넘길 때: 원래 화면 안에서의 자리·크기 비율을 새 화면에 그대로 옮긴다(반·⅓ 자리도 그대로 유지).
    /// 새 화면보다 크면 줄이고, 화면 밖으로 나가지 않게 한다.
    static func move(_ frame: CGRect, from source: CGRect, to destination: CGRect) -> CGRect {
        guard source.width > 0, source.height > 0 else { return frame }
        let sx = destination.width / source.width, sy = destination.height / source.height
        var width = (frame.width * sx).rounded(), height = (frame.height * sy).rounded()
        width = min(width, destination.width)
        height = min(height, destination.height)
        var x = (destination.minX + (frame.minX - source.minX) * sx).rounded()
        var y = (destination.minY + (frame.minY - source.minY) * sy).rounded()
        x = min(max(x, destination.minX), destination.maxX - width)
        y = min(max(y, destination.minY), destination.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// 화면 차례: 왼쪽부터(같으면 위부터). 다음은 오른쪽, 이전은 왼쪽이고 끝에서는 반대쪽 끝으로 돈다.
    static func neighbor(of index: Int, in areas: [CGRect], forward: Bool) -> Int? {
        guard areas.count > 1, areas.indices.contains(index) else { return nil }
        let order = areas.indices.sorted { a, b in
            areas[a].minX != areas[b].minX ? areas[a].minX < areas[b].minX : areas[a].minY < areas[b].minY
        }
        guard let position = order.firstIndex(of: index) else { return nil }
        return order[(position + (forward ? 1 : order.count - 1)) % order.count]
    }
}
