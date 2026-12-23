import AppKit
import EppKit

/// 썸네일, 시각, 닫기 버튼이 있는 탭 하나. 다른 앱으로 끌어다 놓으면 이미지 파일이 넘어간다.
final class CaptureTab: NSView, NSDraggingSource {
    let item: CaptureItem
    /// 끌어다 놓을 때 만드는 평문 사본(보관함 파일은 암호화돼 있다).
    private let fileURL: () -> URL?
    private let imageView = NSImageView()
    private let label: NSTextField
    private let star = NSImageView()
    private let closeButton = NSButton()
    private var mouseDownPoint: CGPoint?

    var onSelect: (() -> Void)?
    var onClose: (() -> Void)?
    /// ⌥를 누른 채 ×를 누르거나, 오른쪽 클릭 메뉴에서 고른다.
    var onCloseAll: (() -> Void)?
    var onCloseOthers: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    /// 오른쪽 클릭 메뉴: 이 캡처만 저장, 보관함 모두 저장.
    var onSave: (() -> Void)?
    var onSaveAll: (() -> Void)?

    var thumbnail: NSImage? {
        get { imageView.image }
        set { imageView.image = newValue }
    }

    var isSelected = false { didSet { applyColors() } }

    init(item: CaptureItem, thumbnail: NSImage?, fileURL: @escaping () -> URL?) {
        self.item = item
        self.fileURL = fileURL
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: EppLanguage.isKorean ? "ko_KR" : "en_US")
        if Calendar.current.isDateInToday(item.date) {
            formatter.timeStyle = .medium
        } else {
            formatter.setLocalizedDateFormatFromTemplate("Mdjmm")
        }
        let time = formatter.string(from: item.date)
        label = NSTextField(labelWithString: item.note ?? time)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 6
        toolTip = [item.note, time, "\(item.width)×\(item.height)"].compactMap { $0 }.joined(separator: "\n")

        imageView.image = thumbnail
        imageView.imageScaling = .scaleProportionallyDown
        label.font = .systemFont(ofSize: 11)
        label.lineBreakMode = .byTruncatingTail
        star.image = NSImage(systemSymbolName: "star.fill", accessibilityDescription: L("고정"))
        star.contentTintColor = .systemYellow
        star.isHidden = !item.isKept
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: L("닫기"))
        closeButton.isBordered = false
        closeButton.imageScaling = .scaleProportionallyDown
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.toolTip = L("삭제 · ⌥를 누른 채 누르면 모두 닫기")
        closeButton.target = self
        closeButton.action = #selector(closeTapped)

        for view in [imageView, label, star, closeButton] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 156),
            heightAnchor.constraint(equalToConstant: 42),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 48),
            imageView.heightAnchor.constraint(equalToConstant: 32),
            star.leadingAnchor.constraint(equalTo: imageView.leadingAnchor, constant: -2),
            star.topAnchor.constraint(equalTo: imageView.topAnchor, constant: -3),
            star.widthAnchor.constraint(equalToConstant: 12),
            star.heightAnchor.constraint(equalToConstant: 12),
            label.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: closeButton.leadingAnchor, constant: -2),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 14),
            closeButton.heightAnchor.constraint(equalToConstant: 14),
        ])
        applyColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    /// 레이어 색은 테마가 바뀌어도 저절로 바뀌지 않아서 다시 칠한다.
    private func applyColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = isSelected ? NSColor.controlAccentColor.withAlphaComponent(0.25).cgColor
                                                : NSColor.labelColor.withAlphaComponent(0.05).cgColor
        }
        label.textColor = isSelected ? .labelColor : .secondaryLabelColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func closeTapped() {
        if NSEvent.modifierFlags.contains(.option), let onCloseAll { onCloseAll() } else { onClose?() }
    }

    /// 오른쪽 클릭(또는 ⌃클릭) 메뉴: 이 캡처 저장, 모두 저장, 이 탭 닫기, 다른 탭 모두 닫기, 모두 닫기.
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        func add(_ title: String, _ symbol: String, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            menu.addItem(item)
        }
        add(L("이 캡처 저장…"), "square.and.arrow.down", #selector(saveFromMenu))
        add(L("모두 저장…"), "square.and.arrow.down.on.square", #selector(saveAllFromMenu))
        menu.addItem(.separator())
        add(L("탭 닫기"), "xmark", #selector(closeFromMenu))
        add(L("다른 탭 모두 닫기…"), "xmark.square", #selector(closeOthersFromMenu))
        add(L("모두 닫기…"), "xmark.square.fill", #selector(closeAllFromMenu))
        return menu
    }

    @objc private func saveFromMenu() { onSave?() }
    @objc private func saveAllFromMenu() { onSaveAll?() }
    @objc private func closeFromMenu() { onClose?() }
    @objc private func closeOthersFromMenu() { onCloseOthers?() }
    @objc private func closeAllFromMenu() { onCloseAll?() }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = event.locationInWindow
        if event.clickCount == 2 { onDoubleClick?() } else { onSelect?() }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint else { return }
        let p = event.locationInWindow
        guard hypot(p.x - start.x, p.y - start.y) > 4 else { return }
        mouseDownPoint = nil
        guard let url = fileURL() else { return }
        let dragItem = NSDraggingItem(pasteboardWriter: url as NSURL)
        dragItem.setDraggingFrame(imageView.frame, contents: imageView.image)
        beginDraggingSession(with: [dragItem], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) { mouseDownPoint = nil }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}
