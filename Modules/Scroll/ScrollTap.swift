import AppKit
import CoreGraphics
import EppKit

/// 모든 스크롤 신호를 중간에서 받아 규칙대로 바꾸는 처리기(CGEvent tap). 손쉬운 사용 권한이 있어야 만들어진다.
/// 메인 스레드 실행 루프에서 돈다. Epp 자신이 보낸 스크롤(스크롤 캡처의 자동 내리기)은 건드리지 않는다.
final class ScrollTap {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private let myPID = Int64(ProcessInfo.processInfo.processIdentifier)

    /// 메인 스레드에서만 바꾸고 읽는다.
    var rule: ScrollRule
    var systemNatural: Bool
    /// 알아본 스크롤 종류가 바뀌었을 때(설정 화면 표시용).
    var onSource: ((ScrollSource) -> Void)?
    private var lastSource: ScrollSource?

    init(rule: ScrollRule, systemNatural: Bool) {
        self.rule = rule
        self.systemNatural = systemNatural
    }

    var isRunning: Bool { port != nil }

    /// 처리기를 만든다. 권한이 없으면 false(나중에 다시 부른다).
    @discardableResult
    func start() -> Bool {
        guard port == nil else { return true }
        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let tap = Unmanaged<ScrollTap>.fromOpaque(refcon).takeUnretainedValue()
            return tap.handle(type, event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        self.port = port
        self.source = source
        return true
    }

    func stop() {
        if let port { CGEvent.tapEnable(tap: port, enable: false); CFMachPortInvalidate(port) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        port = nil
        source = nil
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        // 처리가 늦거나 사용자가 막으면 macOS가 처리기를 끈다. 바로 다시 켠다.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type == .scrollWheel,
              event.getIntegerValueField(.eventSourceUnixProcessID) != myPID else { return Unmanaged.passUnretained(event) }
        let source: ScrollSource = event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 ? .wheel : .smooth
        if source != lastSource {
            lastSource = source
            onSource?(source)
        }
        let input = ScrollDeltas(
            line1: event.getIntegerValueField(.scrollWheelEventDeltaAxis1),
            line2: event.getIntegerValueField(.scrollWheelEventDeltaAxis2),
            fixed1: event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1),
            fixed2: event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2),
            point1: event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1),
            point2: event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2))
        if let d = ScrollRewriter.rewrite(input, source: source, rule: rule, systemNatural: systemNatural) {
            event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: d.line1)
            event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: d.line2)
            event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: d.fixed1)
            event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: d.fixed2)
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: d.point1)
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: d.point2)
        }
        return Unmanaged.passUnretained(event)
    }
}
