import AppKit
import ApplicationServices

/// 앞에 있는 앱의 창을 손쉬운 사용(AX) API로 읽고 옮긴다. 좌표는 주 화면 왼쪽 위가 원점이다.
@MainActor
enum WindowMover {
    enum Failure { case noPermission, noWindow, notMovable, oneDisplay }

    /// 앞에 있는 앱의 지금 창
    static func focusedWindow() -> (app: AXUIElement, window: AXUIElement)? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success, let value,
           CFGetTypeID(value) == AXUIElementGetTypeID() {
            return (app, value as! AXUIElement)
        }
        if AXUIElementCopyAttributeValue(app, kAXMainWindowAttribute as CFString, &value) == .success, let value,
           CFGetTypeID(value) == AXUIElementGetTypeID() {
            return (app, value as! AXUIElement)
        }
        return nil
    }

    static func frame(of window: AXUIElement) -> CGRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let positionValue, let sizeValue else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(positionValue as! AXValue, .cgPoint, &point)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }

    /// 크기 → 자리 → 크기 순서로 정한다. 화면 끝에 걸려 크기가 줄어든 창도 자리를 옮긴 뒤 다시 맞춘다.
    static func setFrame(_ frame: CGRect, of window: AXUIElement) {
        var size = frame.size
        var point = frame.origin
        if let sizeValue = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        }
        if let pointValue = AXValueCreate(.cgPoint, &point) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, pointValue)
        }
        if let sizeValue = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        }
    }

    /// 화면의 쓸 수 있는 영역(메뉴바·Dock 뺌)을 왼쪽 위 원점 좌표로.
    static func usableArea(of screen: NSScreen) -> CGRect {
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        let visible = screen.visibleFrame
        return CGRect(x: visible.minX, y: primaryTop - visible.maxY, width: visible.width, height: visible.height)
    }

    /// 창이 가장 많이 걸친 화면
    static func screen(for frame: CGRect) -> NSScreen? {
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
        func flipped(_ screen: NSScreen) -> CGRect {
            CGRect(x: screen.frame.minX, y: primaryTop - screen.frame.maxY, width: screen.frame.width, height: screen.frame.height)
        }
        return NSScreen.screens.max { a, b in
            let ia = flipped(a).intersection(frame), ib = flipped(b).intersection(frame)
            return (ia.isNull ? 0 : ia.width * ia.height) < (ib.isNull ? 0 : ib.width * ib.height)
        } ?? NSScreen.main
    }

    /// 앞에 있는 창을 그 자리로 보낸다. 실패하면 까닭을 돌려준다.
    static func snap(_ action: SnapAction, cycles: Bool) -> Failure? {
        guard AXIsProcessTrusted() else { return .noPermission }
        guard let (app, window) = focusedWindow(), let current = frame(of: window) else { return .noWindow }
        var settable = DarwinBoolean(false)
        if AXUIElementIsAttributeSettable(window, kAXPositionAttribute as CFString, &settable) == .success, !settable.boolValue {
            return .notMovable
        }
        guard let screen = screen(for: current) else { return .noWindow }
        let area = usableArea(of: screen)
        let target: CGRect
        if action.movesDisplay {
            let screens = NSScreen.screens
            let areas = screens.map(usableArea(of:))
            guard let index = screens.firstIndex(of: screen),
                  let next = SnapLayout.neighbor(of: index, in: areas, forward: action == .nextDisplay) else { return .oneDisplay }
            target = SnapLayout.move(current, from: area, to: areas[next])
        } else {
            target = SnapLayout.target(action, current: current, area: area, cycles: cycles)
        }
        // Chrome 등은 "향상된 손쉬운 사용"이 켜져 있으면 창 크기를 천천히(움직이며) 바꾼다. 옮기는 동안만 끈다.
        let enhanced = "AXEnhancedUserInterface" as CFString
        var flag: CFTypeRef?
        let wasEnhanced = AXUIElementCopyAttributeValue(app, enhanced, &flag) == .success && (flag as? Bool) == true
        if wasEnhanced { AXUIElementSetAttributeValue(app, enhanced, kCFBooleanFalse) }
        setFrame(target, of: window)
        if wasEnhanced { AXUIElementSetAttributeValue(app, enhanced, kCFBooleanTrue) }
        return nil
    }
}
