import AppKit

/// 큰 이미지를 보여 주는 곳. 처음에는 창에 맞추고, 확대·축소·실제 크기, 끌어서 옮기기(스크롤), 핀치 확대를 한다.
/// 비교 중에는 고정한 이미지와 지금 이미지를 나란히 창에 맞춰 보여 준다.
final class ImageStage: NSView {
    private let scrollView = StageScrollView()
    private let imageView = NSImageView()
    private let compareStack = NSStackView()
    private let compareLeft = NSImageView()
    private let compareRight = NSImageView()
    private let messageLabel = NSTextField(labelWithString: "")

    /// 확대 배율이 바뀌면 부른다(상태 줄의 % 표시).
    var onZoomChange: ((CGFloat) -> Void)?
    /// 지금 창에 맞춘 상태인지. 창 크기가 바뀌면 다시 맞춘다.
    private(set) var isFitting = true
    private var imagePointSize: CGSize = .zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true

        imageView.imageScaling = .scaleAxesIndependently
        imageView.animates = true
        imageView.isEditable = false
        scrollView.documentView = imageView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.allowsMagnification = true
        scrollView.minMagnification = 0.02
        scrollView.maxMagnification = 16
        scrollView.drawsBackground = false
        scrollView.contentView = CenteringClipView()
        scrollView.documentView = imageView
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        for view in [compareLeft, compareRight] {
            view.imageScaling = .scaleProportionallyUpOrDown
            view.animates = true
            view.isEditable = false
            view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        }
        compareStack.orientation = .horizontal
        compareStack.distribution = .fillEqually
        compareStack.spacing = 8
        compareStack.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        compareStack.addArrangedSubview(compareLeft)
        compareStack.addArrangedSubview(compareRight)
        compareStack.translatesAutoresizingMaskIntoConstraints = false
        compareStack.isHidden = true
        addSubview(compareStack)

        messageLabel.textColor = .secondaryLabelColor
        messageLabel.alignment = .center
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(messageLabel)

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            compareStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            compareStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            compareStack.topAnchor.constraint(equalTo: topAnchor),
            compareStack.bottomAnchor.constraint(equalTo: bottomAnchor),
            messageLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(magnificationEnded),
                                               name: NSScrollView.didEndLiveMagnifyNotification, object: scrollView)
    }

    required init?(coder: NSCoder) { fatalError() }

    var background: NSColor = .black {
        didSet { layer?.backgroundColor = background.cgColor; needsDisplay = true }
    }

    override func updateLayer() {
        layer?.backgroundColor = background.cgColor
    }

    override var wantsUpdateLayer: Bool { true }

    /// 보여 줄 이미지. `pixelSize`는 이미지의 픽셀 크기(실제 크기 = 화면 픽셀 하나에 이미지 픽셀 하나).
    func show(_ image: NSImage?, pixelSize: CGSize, message: String? = nil) {
        imageView.image = image
        messageLabel.stringValue = message ?? ""
        messageLabel.isHidden = message == nil
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        imagePointSize = image == nil ? .zero : CGSize(width: max(1, pixelSize.width / scale), height: max(1, pixelSize.height / scale))
        imageView.frame = CGRect(origin: .zero, size: imagePointSize)
        zoomToFit()
    }

    /// 비교: 왼쪽은 고정한 이미지, 오른쪽은 지금 이미지. nil이면 비교를 끝낸다.
    func showCompare(left: NSImage?, right: NSImage?) {
        let comparing = left != nil
        compareStack.isHidden = !comparing
        scrollView.isHidden = comparing
        compareLeft.image = left
        compareRight.image = right
    }

    var isComparing: Bool { !compareStack.isHidden }

    // MARK: 확대·축소

    var magnification: CGFloat { scrollView.magnification }

    func zoomToFit() {
        isFitting = true
        guard imagePointSize.width > 0, imagePointSize.height > 0, bounds.width > 0, bounds.height > 0 else {
            onZoomChange?(1)
            return
        }
        // 작은 이미지는 키우지 않는다.
        let fit = min(1, (bounds.width - 16) / imagePointSize.width, (bounds.height - 16) / imagePointSize.height)
        scrollView.magnification = max(scrollView.minMagnification, fit)
        onZoomChange?(scrollView.magnification)
    }

    func zoomToActualSize() { setZoom(1) }
    func zoomIn() { setZoom(scrollView.magnification * 1.25) }
    func zoomOut() { setZoom(scrollView.magnification / 1.25) }

    private func setZoom(_ value: CGFloat) {
        isFitting = false
        let center = CGPoint(x: scrollView.contentView.bounds.midX, y: scrollView.contentView.bounds.midY)
        scrollView.setMagnification(min(max(value, scrollView.minMagnification), scrollView.maxMagnification), centeredAt: center)
        onZoomChange?(scrollView.magnification)
    }

    @objc private func magnificationEnded() {
        isFitting = false
        onZoomChange?(scrollView.magnification)
    }

    override func layout() {
        super.layout()
        if isFitting { zoomToFit() }
    }

    /// 화살표 키는 창이 받아 이미지를 넘긴다(스크롤 보기가 먹지 않게).
    override var acceptsFirstResponder: Bool { false }
}

/// 이미지가 창보다 작을 때 가운데에 둔다.
final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let document = documentView else { return rect }
        if rect.width > document.frame.width { rect.origin.x = (document.frame.width - rect.width) / 2 }
        if rect.height > document.frame.height { rect.origin.y = (document.frame.height - rect.height) / 2 }
        return rect
    }
}

/// 방향키를 먹지 않는 스크롤 보기(키는 창의 단축키 처리로 간다).
final class StageScrollView: NSScrollView {
    override func keyDown(with event: NSEvent) { nextResponder?.keyDown(with: event) }
}
