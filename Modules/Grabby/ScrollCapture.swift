import AppKit
import ApplicationServices
import EppKit
import ScreenCaptureKit

// MARK: - 이어 붙이기

/// 스크롤하며 찍은 같은 크기의 화면들을 겹치는 부분을 찾아 한 장으로 잇는다.
/// 줄(가로 한 줄 픽셀)마다 지문을 만들어, 새 화면이 이전 화면보다 몇 줄 올라갔는지 찾는다.
/// 위·아래에 붙어 움직이지 않는 부분(메뉴 줄 등)은 처음 움직였을 때 찾아 한 번만 넣는다.
final class ScrollStitcher {
    enum Step: Equatable {
        /// 그대로(움직이지 않음)
        case same
        /// 아래로 이만큼(픽셀) 이어 붙임
        case moved(Int)
        /// 겹치는 곳을 못 찾음(너무 빨리 내림)
        case lost
        /// 위로 올라감(아래로만 잇는다)
        case backward
        /// 최대 길이에 닿음
        case full
    }

    let width: Int
    let height: Int
    let maxHeight: Int
    /// 오른쪽 스크롤 막대 자리(픽셀)는 비교하지 않는다. 내리는 동안 나타났다 사라져서.
    let ignoreRight: Int
    private(set) var header = 0
    private(set) var footer = 0
    private var edgesFixed = false
    private let first: CGImage
    private var last: CGImage
    private var slices: [CGImage] = []
    private var prev: Rows
    /// 처음 화면 뒤로 이어 붙인 길이(픽셀)
    private(set) var moved = 0
    var totalHeight: Int { height + moved }

    struct Rows: Equatable {
        var hashes: [UInt64]
        var uniform: [Bool]
    }

    init?(first: CGImage, ignoreRight: Int = 0, maxHeight: Int = 20000) {
        guard first.width > 0, first.height >= 16, let rows = Self.rows(first, ignoreRight: ignoreRight) else { return nil }
        width = first.width
        height = first.height
        self.ignoreRight = ignoreRight
        self.maxHeight = maxHeight
        self.first = first
        last = first
        prev = rows
    }

    func add(_ frame: CGImage) -> Step {
        guard frame.width == width, frame.height == height, let rows = Self.rows(frame, ignoreRight: ignoreRight) else { return .lost }
        // 깜빡이는 글자 커서처럼 몇 줄만 바뀐 것은 움직이지 않은 것으로 본다.
        let changed = zip(rows.hashes, prev.hashes).filter { $0 != $1 }.count
        if changed <= max(2, height / 60) { return .same }
        if !edgesFixed {
            header = 0
            while header < height, rows.hashes[header] == prev.hashes[header] { header += 1 }
            footer = 0
            while footer < height - header, rows.hashes[height - 1 - footer] == prev.hashes[height - 1 - footer] { footer += 1 }
            header = min(header, height * 35 / 100)
            footer = min(footer, height * 35 / 100)
            edgesFixed = true
        }
        let top = header
        if let found = Self.shift(from: prev, to: rows, top: top, bottom: height - footer) {
            let dy = found.dy
            // 창 아래 둥근 모서리처럼 움직이는 내용과 맞지 않는 아래 띠는 처음 이을 때 고정 부분으로 삼는다.
            if moved == 0, found.band > 0 { footer = min(footer + found.band, height * 35 / 100) }
            let bottom = height - footer
            guard height + moved + dy <= maxHeight else { return .full }
            guard let slice = frame.cropping(to: CGRect(x: 0, y: bottom - dy, width: width, height: dy)) else { return .lost }
            slices.append(slice)
            moved += dy
            last = frame
            prev = rows
            return .moved(dy)
        }
        if Self.shift(from: rows, to: prev, top: top, bottom: height - footer) != nil { return .backward }
        // 아직 한 번도 못 이었으면 위·아래 고정 부분을 다음에 다시 찾는다.
        if moved == 0 { edgesFixed = false }
        return .lost
    }

    /// 지금까지 이은 한 장.
    func makeImage() -> CGImage? {
        let total = totalHeight
        guard let context = CGContext(data: nil, width: width, height: total, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: first.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        let bottom = height - footer
        var y = 0
        func draw(_ image: CGImage?, _ rows: Int) {
            guard let image, rows > 0 else { return }
            // CGContext는 왼쪽 아래가 원점이라 위에서부터 쌓을 때 뒤집어 계산한다.
            context.draw(image, in: CGRect(x: 0, y: total - y - rows, width: width, height: rows))
            y += rows
        }
        draw(first.cropping(to: CGRect(x: 0, y: 0, width: width, height: bottom)), bottom)
        for slice in slices { draw(slice, slice.height) }
        draw(last.cropping(to: CGRect(x: 0, y: bottom, width: width, height: footer)), footer)
        return context.makeImage()
    }

    /// `old`에서 `new`로 몇 줄 올라갔는지. top..<bottom(움직이는 부분)만 본다. 못 찾으면 nil.
    /// band: 맨 아래에 이어서 맞지 않은 줄 수(둥근 창 모서리 등). 그 띠는 빼고 판단한다.
    static func shift(from old: Rows, to new: Rows, top: Int, bottom: Int) -> (dy: Int, band: Int)? {
        let body = bottom - top
        let minOverlap = max(8, body / 8)
        let maxBand = (bottom - top) / 6
        guard body > minOverlap + 1 else { return nil }
        var best: (dy: Int, band: Int, ratio: Double, total: Int)?
        for dy in 1...(body - minOverlap) {
            let span = bottom - dy - top
            let allowed = span / 30 + 1
            var match = 0, total = 0, interior = 0, run = 0
            var failed = false
            for i in top..<(bottom - dy) {
                let a = new.hashes[i], b = old.hashes[i + dy]
                // 둘 다 같은 빈 줄이면 알려 주는 게 없어 세지 않는다.
                if a == b, new.uniform[i], old.uniform[i + dy] { continue }
                total += 1
                if a == b {
                    match += 1
                    interior += run
                    run = 0
                    if interior > allowed { failed = true; break }
                } else {
                    run += 1
                    if run > maxBand { failed = true; break }
                }
            }
            // 끝에 이어진 틀린 줄(run)은 아래 띠로 보고 뺀다.
            let counted = total - run
            guard !failed, interior <= allowed, counted >= 6, span - run >= minOverlap else { continue }
            let ratio = Double(match) / Double(counted)
            if let current = best {
                if ratio > current.ratio + 0.001 || (abs(ratio - current.ratio) <= 0.001 && counted > current.total) {
                    best = (dy, run, ratio, counted)
                }
            } else {
                best = (dy, run, ratio, counted)
            }
        }
        return best.map { ($0.dy, $0.band) }
    }

    /// 줄마다 지문(색을 조금 뭉개서 만든 값)과 한 가지 색으로만 된 줄인지.
    static func rows(_ image: CGImage, ignoreRight: Int) -> Rows? {
        let w = image.width, h = image.height
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let pixels = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        let columns = max(1, w - ignoreRight)
        var hashes = [UInt64](repeating: 0, count: h)
        var uniform = [Bool](repeating: true, count: h)
        for row in 0..<h {
            // 비트맵 메모리의 첫 줄이 이미지 맨 위다.
            let base = row * w * 4
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            let firstValue = (UInt32(pixels[base] >> 2) << 16) | (UInt32(pixels[base + 1] >> 2) << 8) | UInt32(pixels[base + 2] >> 2)
            var same = true
            var x = 0
            while x < columns {
                let p = base + x * 4
                let value = (UInt32(pixels[p] >> 2) << 16) | (UInt32(pixels[p + 1] >> 2) << 8) | UInt32(pixels[p + 2] >> 2)
                if value != firstValue { same = false }
                hash = (hash ^ UInt64(value)) &* 0x100_0000_01b3
                x += 2
            }
            hashes[row] = hash
            uniform[row] = same
        }
        return Rows(hashes: hashes, uniform: uniform)
    }
}

// MARK: - 영역 고르기

/// 스크롤 캡처할 영역을 고른다. 끌어서 네모를 그리거나, 창을 한 번 누르면 그 창 전체.
/// 화면은 멈추지 않는다(고른 뒤 그 자리를 계속 찍어야 하므로).
@MainActor
final class ScrollAreaPicker {
    /// rect: 그 화면 왼쪽 위 기준 포인트 좌표. 취소하면 nil.
    private let completion: (CGRect?, NSScreen?) -> Void
    private var window: NSWindow?
    private var screen: NSScreen?

    init(completion: @escaping (CGRect?, NSScreen?) -> Void) {
        self.completion = completion
    }

    func show() {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else {
            completion(nil, nil)
            return
        }
        self.screen = screen
        let view = ScrollPickerView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.windows = WindowList.windows(on: screen.displayID).map(\.rect)
        view.onDone = { [weak self] rect in self?.finish(rect) }
        let window = PickerWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .screenSaver
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.acceptsMouseMovedEvents = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.setFrame(screen.frame, display: false)
        window.contentView = view
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
    }

    func cancel() { finish(nil) }

    private func finish(_ rect: CGRect?) {
        guard let window else { return }
        window.orderOut(nil)
        self.window = nil
        completion(rect, screen)
    }

    private final class PickerWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }
}

private final class ScrollPickerView: NSView {
    var windows: [CGRect] = []
    var onDone: ((CGRect?) -> Void)?
    private var start: CGPoint?
    private var dragRect: CGRect?
    private var hover: CGRect?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect, .cursorUpdate], owner: self))
    }

    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }

    private var selection: CGRect? { dragRect ?? hover }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(rect: bounds)
        if let selection { path.append(NSBezierPath(rect: selection)) }
        path.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.35).setFill()
        path.fill()
        if let selection {
            NSColor.systemBlue.setStroke()
            let outline = NSBezierPath(rect: selection.insetBy(dx: -1, dy: -1))
            outline.lineWidth = 2
            outline.stroke()
        }
        let hint = L("스크롤 캡처: 내릴 영역을 끌어서 고르거나 창을 누르세요 · Esc 취소") as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white]
        let size = hint.size(withAttributes: attributes)
        let box = CGRect(x: (bounds.width - size.width) / 2 - 16, y: 60, width: size.width + 32, height: size.height + 16)
        NSColor.black.withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: box, xRadius: 10, yRadius: 10).fill()
        hint.draw(at: CGPoint(x: box.minX + 16, y: box.minY + 8), withAttributes: attributes)
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let found = windows.first { $0.contains(p) }
        if found != hover { hover = found; needsDisplay = true }
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        dragRect = nil
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let p = convert(event.locationInWindow, from: nil)
        dragRect = CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let rect = dragRect, rect.width >= 40, rect.height >= 40 {
            onDone?(rect.integral)
        } else if let window = windows.first(where: { $0.contains(p) }) {
            onDone?(window.integral)
        } else {
            dragRect = nil
            needsDisplay = true
        }
        start = nil
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onDone?(nil) } else { super.keyDown(with: event) }
    }
}

// MARK: - 찍으며 잇기

/// 고른 영역을 계속 찍어 잇는다. 자동으로 내리기(손쉬운 사용 권한)와 직접 내리기를 함께 받는다.
/// Epp의 창(테두리·조절 막대·알림)은 찍히지 않게 뺀다.
@MainActor
final class ScrollCaptureSession: NSObject {
    private let rect: CGRect
    private let screen: NSScreen
    private let scale: CGFloat
    private let completion: (CaptureResult?) -> Void
    private var outline: NSWindow?
    private var panel: NSPanel?
    private let status = NSTextField(labelWithString: "")
    private let autoButton = NSButton()
    private var stitcher: ScrollStitcher?
    private var running = true
    private var isAuto = false
    private var scrollStep: CGFloat
    private var stillCount = 0
    private var filter: SCContentFilter?
    private var monitors: [Any] = []
    private var loop: Task<Void, Never>?

    init(rect: CGRect, screen: NSScreen, completion: @escaping (CaptureResult?) -> Void) {
        self.rect = rect
        self.screen = screen
        scale = screen.backingScaleFactor
        self.completion = completion
        scrollStep = max(60, rect.height * 0.6)
        super.init()
    }

    /// 이 화면의 전역 좌표(왼쪽 아래 원점)
    private var globalRect: CGRect {
        CGRect(x: screen.frame.minX + rect.minX, y: screen.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    /// 마우스 이벤트용 전역 좌표(왼쪽 위 원점)의 영역 가운데
    private var eventCenter: CGPoint {
        let primary = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        return CGPoint(x: globalRect.midX, y: primary - globalRect.midY)
    }

    func start() {
        showOutline()
        showPanel()
        setStatus(L("준비 중…"))
        let key: (NSEvent) -> Bool = { [weak self] event in
            guard let self else { return false }
            switch event.keyCode {
            case 53: self.cancel(); return true
            case 36, 76: self.finish(); return true
            default: return false
            }
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { key($0) ? nil : $0 }) { monitors.append(local) }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { _ = key($0) }) { monitors.append(global) }
        loop = Task { [weak self] in await self?.run() }
    }

    private func run() async {
        guard let firstFrame = await grab(),
              let stitcher = ScrollStitcher(first: firstFrame, ignoreRight: Int(16 * scale)) else {
            Toast.show(L("이 영역을 찍지 못했어요"))
            cancel()
            return
        }
        self.stitcher = stitcher
        if AXIsProcessTrusted() {
            setAuto(true)
        } else {
            setStatus(L("직접 천천히 내려 주세요 · 자동으로 내리려면 손쉬운 사용 권한이 필요해요"))
        }
        while running, !Task.isCancelled {
            if isAuto {
                postScroll()
                try? await Task.sleep(nanoseconds: 380_000_000)
            } else {
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
            guard running, let frame = await grab(), running else { continue }
            handle(stitcher.add(frame), stitcher)
        }
    }

    private func handle(_ step: ScrollStitcher.Step, _ stitcher: ScrollStitcher) {
        switch step {
        case .moved:
            stillCount = 0
            setStatus(isAuto ? L("자동으로 내리는 중 · %ld픽셀", stitcher.totalHeight) : L("이어 붙이는 중 · %ld픽셀", stitcher.totalHeight))
        case .same, .lost, .backward:
            if !isAuto {
                if step == .lost { setStatus(L("너무 빨라요 · 조금 올렸다가 천천히 내려 주세요")) }
                if step == .backward { setStatus(L("아래로 내릴 때만 이어 붙여요")) }
                return
            }
            // 끝에서는 화면이 튕기며 조금씩 달라 보여서, 이어 붙이지 못한 횟수로 끝을 안다.
            if step == .lost { scrollStep = max(40, scrollStep / 2) }
            stillCount += 1
            guard stillCount >= 4 else { return }
            if stitcher.moved == 0 {
                setAuto(false)
                setStatus(L("자동으로 내려가지 않아요 · 직접 천천히 내려 주세요"))
            } else {
                finish()   // 끝까지 내려왔다.
            }
        case .full:
            Toast.show(L("가장 긴 길이에 닿아 멈췄어요"))
            finish()
        }
    }

    private func setAuto(_ on: Bool) {
        isAuto = on && AXIsProcessTrusted()
        stillCount = 0
        autoButton.title = isAuto ? L("자동 멈추기") : L("자동으로 내리기")
        if isAuto {
            CGWarpMouseCursorPosition(eventCenter)
            setStatus(L("자동으로 내리는 중 · 마우스를 움직이지 마세요"))
        } else if stitcher != nil {
            setStatus(L("직접 천천히 내려 주세요 · 다 되면 완료(↩)"))
        }
    }

    @objc private func toggleAuto() {
        if !isAuto, !AXIsProcessTrusted() {
            setStatus(L("자동으로 내리려면 Epp 설정 → 일반 → 권한에서 손쉬운 사용을 허용해 주세요"))
            return
        }
        setAuto(!isAuto)
    }

    private func postScroll() {
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -Int32(scrollStep), wheel2: 0, wheel3: 0)
        event?.location = eventCenter
        event?.post(tap: .cghidEventTap)
    }

    private func grab() async -> CGImage? {
        do {
            if filter == nil {
                let content = try await ScreenCapturer.content(refresh: true)
                guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { return nil }
                let mine = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
                filter = SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: [])
            }
            guard let filter else { return nil }
            let config = SCStreamConfiguration()
            config.sourceRect = rect
            config.width = Int((rect.width * scale).rounded())
            config.height = Int((rect.height * scale).rounded())
            config.showsCursor = false
            config.captureResolution = .best
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            EventLog.write("스크롤 캡처: 찍기 실패 \(error)")
            return nil
        }
    }

    // MARK: 끝내기

    @objc func finish() {
        guard running else { return }
        let image = stitcher?.makeImage()
        let height = stitcher?.totalHeight ?? 0
        close()
        guard let image else { completion(nil); return }
        EventLog.write("스크롤 캡처: \(image.width)×\(height)")
        completion(CaptureResult(image: image, pixelScale: scale, rect: rect, displayID: screen.displayID,
                                 screenFrame: screen.frame, remembersArea: false))
    }

    @objc func cancel() {
        guard running else { return }
        close()
        completion(nil)
    }

    private func close() {
        running = false
        loop?.cancel()
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        outline?.orderOut(nil)
        panel?.orderOut(nil)
        outline = nil
        panel = nil
    }

    // MARK: 창

    private func showOutline() {
        let window = NSWindow(contentRect: globalRect.insetBy(dx: -4, dy: -4), styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.contentView = OutlineView()
        window.orderFrontRegardless()
        outline = window
    }

    private func showPanel() {
        status.font = .systemFont(ofSize: 12)
        status.textColor = .labelColor
        status.lineBreakMode = .byTruncatingTail
        status.widthAnchor.constraint(equalToConstant: 300).isActive = true
        autoButton.bezelStyle = .rounded
        autoButton.title = L("자동으로 내리기")
        autoButton.target = self
        autoButton.action = #selector(toggleAuto)
        let done = NSButton(title: L("완료 ↩"), target: self, action: #selector(finish))
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"
        let cancel = NSButton(title: L("취소 esc"), target: self, action: #selector(cancel))
        cancel.bezelStyle = .rounded
        let stack = NSStackView(views: [status, autoButton, done, cancel])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 8)
        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 10
        background.layer?.masksToBounds = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            stack.topAnchor.constraint(equalTo: background.topAnchor),
            stack.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])
        let size = stack.fittingSize
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = background
        // 영역 바로 아래, 자리가 없으면 영역 안쪽 아래에 둔다.
        let visible = screen.visibleFrame
        var origin = CGPoint(x: globalRect.midX - size.width / 2, y: globalRect.minY - 10 - size.height)
        if origin.y < visible.minY { origin.y = max(visible.minY, globalRect.minY + 12) }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        panel.setFrameOrigin(origin)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    private func setStatus(_ text: String) { status.stringValue = text }

    private final class OutlineView: NSView {
        override func draw(_ dirtyRect: NSRect) {
            let path = NSBezierPath(rect: bounds.insetBy(dx: 2, dy: 2))
            path.lineWidth = 2
            path.setLineDash([6, 4], count: 2, phase: 0)
            NSColor.systemBlue.setStroke()
            path.stroke()
        }
    }
}
