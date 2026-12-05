import AppKit
import EppKit
import SwiftUI
import UniformTypeIdentifiers

/// 이미지 보기 창. 왼쪽 폴더 목록, 오른쪽 위 이미지 줄, 그 아래 큰 이미지, 맨 아래 정보 줄.
/// 키(← → ↑ ↓ Space 등)는 창이 앞에 있을 때 여기서 받는다.
@MainActor
final class ViewerWindowController: NSWindowController, NSWindowDelegate {
    let model: ViewerModel
    private var keyMonitor: Any?

    init(model: ViewerModel) {
        self.model = model
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = L("이미지 보기")
        window.collectionBehavior.insert(.fullScreenPrimary)
        super.init(window: window)
        EppWindows.prepare(window, autosaveName: "ImageViewer", minSize: NSSize(width: 720, height: 460))
        window.delegate = self
        window.contentView = NSHostingView(rootView: ViewerView(model: model))
        model.toggleFullScreen = { [weak window] in window?.toggleFullScreen(nil) }
        model.windowFrame = { [weak window] in window?.isVisible == true ? window?.frame : nil }
    }

    required init?(coder: NSCoder) { fatalError() }

    func show() {
        startKeys()
        EppWindows.show(window)
    }

    override func close() {
        super.close()
        stopKeys()
    }

    func windowWillClose(_ notification: Notification) {
        stopKeys()
        model.windowClosed()
    }

    /// 다른 앱에서 파일을 옮기거나 지웠을 수 있으니 돌아올 때 폴더를 다시 읽는다.
    func windowDidBecomeKey(_ notification: Notification) {
        model.reload()
    }

    func windowDidEnterFullScreen(_ notification: Notification) { model.isFullScreen = true }
    func windowDidExitFullScreen(_ notification: Notification) { model.isFullScreen = false }

    private func startKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] incoming in
            nonisolated(unsafe) let event = incoming
            return MainActor.assumeIsolated {
                guard let self, event.window === self.window else { return event }
                return self.handle(event) ? nil : event
            }
        }
    }

    private func stopKeys() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// 키 이름. 한글 입력 중에도 I가 "ㅑ"가 되지 않게 글자·숫자는 키 자리(US 배열)로 읽는다.
    static func keyName(_ event: NSEvent) -> String {
        let byPosition: [UInt16: String] = [
            8: "c", 15: "r", 31: "o", 1: "s", 34: "i", 35: "p", 14: "e", 17: "t",
            29: "0", 25: "9", 24: "=", 27: "-", 69: "+", 78: "-", 51: "\u{7f}",
        ]
        if let name = byPosition[event.keyCode] { return name }
        return event.charactersIgnoringModifiers?.lowercased() ?? ""
    }

    /// 창 안 키. 글을 입력하는 중(이름 칸 등)에는 받지 않는다.
    private func handle(_ event: NSEvent) -> Bool {
        if window?.firstResponder is NSText { return false }
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = Self.keyName(event)
        if mods == .command {
            switch key {
            case "c": model.copyCurrent(); return true
            case "r": model.revealInFinder(); return true
            case "o": model.chooseFolderToOpen(); return true
            case "\u{7f}": model.trashCurrent(); return true
            case "=", "+": model.stage.zoomIn(); return true
            case "-": model.stage.zoomOut(); return true
            case "0": model.stage.zoomToActualSize(); return true
            case "9": model.stage.zoomToFit(); return true
            default: return false
            }
        }
        guard mods.isEmpty || mods == .shift else { return false }
        switch Int(event.keyCode) {
        case 123: model.previous(); return true        // ←
        case 124: model.next(); return true            // →
        case 126: model.moveFolder(-1); return true    // ↑
        case 125: model.moveFolder(1); return true     // ↓
        case 115: model.first(); return true           // Home (fn ←)
        case 119: model.last(); return true            // End (fn →)
        case 49: model.toggleFullScreen(); return true // Space
        case 36: model.openInDefaultApp(); return true // Return
        case 53:                                       // Esc
            if model.isSlideshow { model.stopSlideshow(); return true }
            if model.compareURL != nil { model.toggleCompare(); return true }
            if model.isFullScreen { model.toggleFullScreen(); return true }
            return false
        default: break
        }
        if model.isSlideshow, key != "p" { model.stopSlideshow() }
        switch key {
        case "=", "+": model.stage.zoomIn()
        case "-": model.stage.zoomOut()
        case "0": model.stage.zoomToActualSize()
        case "9": model.stage.zoomToFit()
        case "r": model.rotate(clockwise: mods != .shift)
        case "s": model.toggleStar()
        case "i": model.showInfo.toggle()
        case "c": model.toggleCompare()
        case "p": model.toggleSlideshow()
        case "e": model.annotateCurrent()
        case "t": model.pinCurrent()
        default: return false
        }
        return true
    }
}

// MARK: - 화면

struct ViewerView: View {
    @ObservedObject var model: ViewerModel
    @ObservedObject private var settings: ViewerSettings

    init(model: ViewerModel) {
        self.model = model
        settings = model.settings
    }

    var body: some View {
        HStack(spacing: 0) {
            if !model.isFullScreen {
                FolderSidebar(model: model)
                    .frame(width: 220)
                Divider()
            }
            VStack(spacing: 0) {
                if !model.isFullScreen {
                    ViewerToolbar(model: model)
                    Divider()
                    ThumbnailStrip(model: model)
                        .frame(height: 112)
                    Divider()
                }
                ZStack {
                    StageView(stage: model.stage)
                    StageOverlay(model: model)
                }
                if !model.isFullScreen {
                    Divider()
                    StatusLine(model: model)
                }
            }
            if model.showInfo && !model.isFullScreen {
                Divider()
                InfoPanel(model: model)
                    .frame(width: 250)
            }
        }
        .onChange(of: settings.background) { model.applyBackground() }
    }
}

/// 왼쪽: 즐겨찾기 폴더와 펼친 하위 폴더
struct FolderSidebar: View {
    @ObservedObject var model: ViewerModel
    @ObservedObject private var settings: ViewerSettings

    init(model: ViewerModel) {
        self.model = model
        settings = model.settings
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        Text(L("폴더")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 4)
                        ForEach(model.rows) { row in
                            FolderRowView(model: model, row: row)
                                .id(row.path)
                        }
                    }
                    .padding(.horizontal, 6)
                }
                .onChange(of: model.folder) {
                    if let path = model.folder?.path { withAnimation { proxy.scrollTo(path) } }
                }
            }
            Divider()
            Button {
                model.chooseFolderToAdd()
            } label: {
                Label(L("폴더 추가…"), systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.borderless)
            .padding(10)
        }
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.5))
    }
}

struct FolderRowView: View {
    @ObservedObject var model: ViewerModel
    let row: ViewerModel.FolderRow

    var body: some View {
        let selected = model.folder?.path == row.path
        let count = model.counts[row.path] ?? -1
        HStack(spacing: 4) {
            Button {
                model.toggleExpanded(row.path)
            } label: {
                Image(systemName: model.expanded.contains(row.path) ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 12)
                    .opacity(model.hasChildren(row.path) ? 1 : 0)
            }
            .buttonStyle(.plain)
            .disabled(!model.hasChildren(row.path))
            .accessibilityLabel(model.expanded.contains(row.path) ? L("하위 폴더 접기") : L("하위 폴더 펼치기"))
            .accessibilityHidden(!model.hasChildren(row.path))
            Image(systemName: row.symbol)
                .frame(width: 18)
                .foregroundStyle(selected ? Color.white : Color.accentColor)
            Text(row.title).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            if count > 0 {
                Text("\(count)").font(.caption).monospacedDigit()
                    .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
            }
        }
        .padding(.leading, CGFloat(row.depth) * 14 + 4)
        .padding(.trailing, 8)
        .padding(.vertical, 4)
        .foregroundStyle(selected ? Color.white : Color.primary)
        .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.accentColor : Color.clear))
        .contentShape(Rectangle())
        .onTapGesture { model.open(folder: URL(fileURLWithPath: row.path)) }
        .onAppear { model.loadCount(row.path) }
        .contextMenu {
            Button(L("Finder에서 보기")) { NSWorkspace.shared.open(URL(fileURLWithPath: row.path)) }
            if row.removable {
                Button(L("즐겨찾기에서 빼기")) { model.settings.removeFavorite(row.path) }
            } else if row.depth > 0 {
                Button(L("즐겨찾기에 추가")) { model.settings.addFavorite(URL(fileURLWithPath: row.path)) }
            }
        }
    }
}

/// 이미지 줄 위: 지금 폴더 경로, 정렬, 별표만, 비교, 슬라이드쇼, 정보
struct ViewerToolbar: View {
    @ObservedObject var model: ViewerModel

    var body: some View {
        HStack(spacing: 10) {
            Text(pathText).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            Spacer()
            Menu {
                ForEach(ImageSort.Key.allCases) { key in
                    Button {
                        model.setSort(ImageSort(key: key, ascending: model.sort.ascending))
                    } label: {
                        if model.sort.key == key { Label(key.title, systemImage: "checkmark") } else { Text(key.title) }
                    }
                }
                Divider()
                Button(model.sort.ascending ? L("거꾸로 정렬") : L("차례로 정렬")) {
                    model.setSort(ImageSort(key: model.sort.key, ascending: !model.sort.ascending))
                }
            } label: {
                Label(model.sort.key.title, systemImage: "arrow.up.arrow.down")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(L("정렬"))
            toolButton(model.showStarredOnly ? "star.fill" : "star", L("별표한 것만 보기"), on: model.showStarredOnly) {
                model.showStarredOnly.toggle()
            }
            toolButton("rectangle.split.2x1", L("나란히 비교 (C)"), on: model.compareURL != nil) { model.toggleCompare() }
            toolButton(model.isSlideshow ? "pause.fill" : "play.fill", L("슬라이드쇼 (P)"), on: model.isSlideshow) {
                model.toggleSlideshow()
            }
            toolButton("arrow.up.left.and.arrow.down.right", L("크게 보기 (Space)"), on: false) { model.toggleFullScreen() }
            toolButton("info.circle", L("정보 (I)"), on: model.showInfo) { model.showInfo.toggle() }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
    }

    /// 지금 폴더 경로(끝의 세 단계만)
    private var pathText: String {
        guard let folder = model.folder else { return L("폴더를 고르세요") }
        let parts = folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~").split(separator: "/")
        return (parts.count > 3 ? "… › " : "") + parts.suffix(3).joined(separator: " › ")
    }

    private func toolButton(_ symbol: String, _ help: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 24, height: 22)
                .foregroundStyle(on ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.borderless)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// 이미지 줄. 지금 이미지는 파란 테두리, 누르면 그 이미지, 끌어서 다른 앱에 놓을 수 있다.
struct ThumbnailStrip: View {
    @ObservedObject var model: ViewerModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(Array(model.files.enumerated()), id: \.element.id) { i, file in
                        ThumbnailCell(file: file, selected: model.index == i, starred: model.starred.contains(file.url))
                            .id(file.url)
                            .onTapGesture { model.select(i) }
                            .onDrag { NSItemProvider(contentsOf: file.url) ?? NSItemProvider() }
                            .contextMenu { ImageMenu(model: model, index: i) }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            .onChange(of: model.index) {
                if let file = model.current { withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(file.url, anchor: .center) } }
            }
            .onAppear {
                if let file = model.current { proxy.scrollTo(file.url, anchor: .center) }
            }
        }
    }
}

struct ThumbnailCell: View {
    let file: ImageFile
    let selected: Bool
    let starred: Bool
    @State private var image: NSImage?

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let image {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Rectangle().fill(Color.secondary.opacity(0.12))
                    }
                }
                .frame(width: 104, height: 70)
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(selected ? Color.accentColor : Color.clear, lineWidth: 3).padding(-2))
                if starred {
                    Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(.yellow)
                        .padding(3).background(Circle().fill(.black.opacity(0.45))).padding(4)
                }
            }
            Text(file.name).font(.caption2).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                .frame(width: 104)
        }
        .onAppear {
            ThumbnailCache.shared.load(file.url) { image = $0 }
        }
    }
}

/// 이미지를 오른쪽 클릭했을 때 메뉴(이미지 줄·큰 이미지 같음)
struct ImageMenu: View {
    @ObservedObject var model: ViewerModel
    let index: Int

    var body: some View {
        Button(L("복사")) { model.select(index); model.copyCurrent() }
        Button(L("Finder에서 보기")) { model.select(index); model.revealInFinder() }
        Button(L("기본 앱으로 열기")) { model.select(index); model.openInDefaultApp() }
        Divider()
        Button(L("캡처로 표시하기 (E)")) { model.select(index); model.annotateCurrent() }
        Button(L("화면에 띄우기 (T)")) { model.select(index); model.pinCurrent() }
        Divider()
        Button(model.files.indices.contains(index) && model.starred.contains(model.files[index].url) ? L("별표 빼기 (S)") : L("별표 (S)")) {
            model.select(index); model.toggleStar()
        }
        Button(L("휴지통으로 보내기 (⌘⌫)")) { model.select(index); model.trashCurrent() }
    }
}

/// 큰 이미지(AppKit 보기)를 SwiftUI에 넣는다.
struct StageView: NSViewRepresentable {
    let stage: ImageStage
    func makeNSView(context: Context) -> ImageStage { stage }
    func updateNSView(_ nsView: ImageStage, context: Context) {}
}

/// 큰 이미지 위: 이전·다음 단추, 확대 단추, 키 안내
struct StageOverlay: View {
    @ObservedObject var model: ViewerModel
    @State private var hovering = false

    var body: some View {
        ZStack {
            if model.files.count > 1 && model.compareURL == nil {
                HStack {
                    roundButton("chevron.left", L("이전 이미지")) { model.previous() }
                    Spacer()
                    roundButton("chevron.right", L("다음 이미지")) { model.next() }
                }
                .padding(.horizontal, 14)
                .opacity(hovering ? 1 : 0)
            }
            VStack {
                Spacer()
                HStack(alignment: .bottom) {
                    if !model.isFullScreen && model.current != nil {
                        Text(L("← → 넘기기 · Space 크게 보기 · S 별표 · C 비교"))
                            .font(.caption).foregroundStyle(.white.opacity(0.8))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.45)))
                    }
                    Spacer()
                    if model.current != nil && model.compareURL == nil {
                        HStack(spacing: 2) {
                            smallButton("minus", L("축소 (-)")) { model.stage.zoomOut() }
                            Button(L("맞춤")) { model.stage.zoomToFit() }.buttonStyle(.borderless).help(L("창에 맞추기 (9)"))
                            Button("\(model.zoomPercent)%") { model.stage.zoomToActualSize() }
                                .buttonStyle(.borderless).monospacedDigit().help(L("실제 크기 (0)"))
                            smallButton("plus", L("확대 (+)")) { model.stage.zoomIn() }
                            smallButton("rotate.right", L("돌려 보기 (R)")) { model.rotate() }
                        }
                        .font(.caption)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.55)))
                    }
                }
                .padding(12)
                .opacity(hovering || !model.isFullScreen ? 1 : 0)
            }
        }
        .onHover { hovering = $0 }
        .contextMenu { if let index = model.index { ImageMenu(model: model, index: index) } }
        .onDrag { model.current.flatMap { NSItemProvider(contentsOf: $0.url) } ?? NSItemProvider() }
    }

    private func roundButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(.black.opacity(0.35)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func smallButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 22, height: 20) }
            .buttonStyle(.borderless).help(help).accessibilityLabel(help)
    }
}

/// 맨 아래 줄: 이름 · 크기 · 용량 · 날짜 · 몇 번째
struct StatusLine: View {
    @ObservedObject var model: ViewerModel

    var body: some View {
        HStack(spacing: 16) {
            if let file = model.current {
                if model.starred.contains(file.url) { Image(systemName: "star.fill").foregroundStyle(.yellow) }
                Text(file.name).lineLimit(1).truncationMode(.middle)
                if let info = model.currentInfo, info.pixelWidth > 0 { Text("\(info.pixelWidth) × \(info.pixelHeight)") }
                Text(ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file))
                Text((model.currentInfo?.taken ?? file.modified).formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(ViewerFormat.locale)))
                if model.compareURL != nil { Text(L("비교 중")).foregroundStyle(Color.accentColor) }
                Spacer()
                Text("\((model.index ?? 0) + 1) / \(model.files.count)").monospacedDigit()
            } else {
                Spacer()
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 26)
    }
}

/// 오른쪽 정보: 파일과 사진 속 정보(카메라·날짜·위치)
struct InfoPanel: View {
    @ObservedObject var model: ViewerModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("정보")).font(.headline)
                if let file = model.current {
                    let info = model.info ?? model.currentInfo
                    row(L("이름"), file.name)
                    if let info, info.pixelWidth > 0 { row(L("크기"), "\(info.pixelWidth) × \(info.pixelHeight)") }
                    row(L("용량"), ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file))
                    row(L("종류"), file.kind.uppercased())
                    if let taken = info?.taken { row(L("찍은 날짜"), taken.formatted(Date.FormatStyle(date: .long, time: .shortened).locale(ViewerFormat.locale))) }
                    row(L("만든 날짜"), file.created.formatted(Date.FormatStyle(date: .long, time: .shortened).locale(ViewerFormat.locale)))
                    row(L("고친 날짜"), file.modified.formatted(Date.FormatStyle(date: .long, time: .shortened).locale(ViewerFormat.locale)))
                    if let camera = info?.camera { row(L("카메라"), camera) }
                    if let lens = info?.lens { row(L("렌즈"), lens) }
                    if let exposure = info?.exposure { row(L("촬영 값"), exposure) }
                    if let lat = info?.latitude, let lon = info?.longitude {
                        row(L("위치"), String(format: "%.5f, %.5f", lat, lon))
                        Button(L("지도에서 보기")) {
                            if let url = URL(string: "https://maps.apple.com/?ll=\(lat),\(lon)&q=\(lat),\(lon)") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                    row(L("위치(파일)"), file.url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                } else {
                    Text(L("고른 이미지가 없어요")).foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled)
        }
    }
}

/// 날짜를 Epp 언어로 쓴다(Mac 지역 설정이 영어여도 한국어 화면이면 한국어 날짜).
enum ViewerFormat {
    static var locale: Locale { Locale(identifier: EppLanguage.isKorean ? "ko_KR" : "en_US") }
}
