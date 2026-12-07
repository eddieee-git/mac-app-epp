import AppKit
import EppKit

/// 끌어 놓은 스티커를 화면 가장자리나 가까운 스티커에 맞춰 붙인다. 가로와 세로를 따로, 가장 가까운 것 하나에만 붙는다.
enum StickySnap {
    /// 이만큼 가까우면 붙는다.
    static let threshold: CGFloat = 10
    /// 옆에 나란히 붙일 때 띄우는 간격.
    static let gap: CGFloat = 8
    /// 정렬(왼쪽·오른쪽·위·아래 맞춤)은 이만큼 가까이 있는 스티커끼리만 한다.
    private static let alignReach: CGFloat = 80

    static func snapped(_ frame: NSRect, screen: NSRect, others: [NSRect]) -> NSPoint {
        let w = frame.width, h = frame.height
        var xs: [CGFloat] = [screen.minX, screen.maxX - w]
        var ys: [CGFloat] = [screen.minY, screen.maxY - h]
        for o in others {
            let overlapsV = frame.minY < o.maxY + threshold && frame.maxY > o.minY - threshold
            let overlapsH = frame.minX < o.maxX + threshold && frame.maxX > o.minX - threshold
            let nearV = frame.minY < o.maxY + alignReach && frame.maxY > o.minY - alignReach
            let nearH = frame.minX < o.maxX + alignReach && frame.maxX > o.minX - alignReach
            if overlapsV { xs += [o.maxX + gap, o.minX - gap - w] }
            if nearV { xs += [o.minX, o.maxX - w] }
            if overlapsH { ys += [o.minY - gap - h, o.maxY + gap] }
            if nearH { ys += [o.maxY - h, o.minY] }
        }
        return NSPoint(x: nearest(frame.minX, xs) ?? frame.minX, y: nearest(frame.minY, ys) ?? frame.minY)
    }

    private static func nearest(_ value: CGFloat, _ candidates: [CGFloat]) -> CGFloat? {
        candidates.filter { abs($0 - value) <= threshold }.min { abs($0 - value) < abs($1 - value) }
    }
}

/// 제목을 잡고 끄는 동안 스티커 자리. 잡은 자리(마우스와 창의 거리)를 그대로 지키고,
/// 마우스가 있는 화면의 메뉴바 아래로만 제목이 숨지 않게 위쪽만 막는다(다른 모니터로 넘어가도 같다).
enum StickyDrag {
    static func origin(start: NSPoint, delta: CGVector, height: CGFloat, mouse: NSPoint, screens: [NSRect]) -> NSPoint {
        var origin = NSPoint(x: start.x + delta.dx, y: start.y + delta.dy)
        if let screen = screens.first(where: { NSMouseInRect(mouse, $0.insetBy(dx: 0, dy: -40), false) }) {
            origin.y = min(origin.y, screen.maxY - height)
        }
        return origin
    }
}
