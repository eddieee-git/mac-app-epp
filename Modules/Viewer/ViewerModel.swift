import AppKit
import Combine
import EppKit
import UniformTypeIdentifiers

/// 이미지 보기 창의 상태: 고른 폴더, 그 폴더의 이미지, 지금 보는 이미지, 확대·비교·슬라이드쇼.
@MainActor
final class ViewerModel: ObservableObject {
    let settings: ViewerSettings
    let stage = ImageStage()

    /// 다른 기능에 보내는 부탁(캡처로 표시하기, 화면에 띄우기). 받을 기능이 꺼져 있으면 Epp가 그 설정을 연다.
    var send: (EppRequest) -> Bool = { _ in false }
    /// 창을 전체 화면으로/되돌리기
    var toggleFullScreen: () -> Void = {}
    /// 창 자리. 알림을 창 아래쪽에 띄운다.
    var windowFrame: () -> NSRect? = { nil }

    private var toastPlace: EppToast.Place { windowFrame().map { .below($0) } ?? .bottom }

    @Published private(set) var folder: URL?
    @Published private(set) var allFiles: [ImageFile] = []
    @Published private(set) var files: [ImageFile] = []
    @Published private(set) var index: Int?
    @Published private(set) var starred: Set<URL> = []
    @Published var showStarredOnly = false { didSet { applyFilter(keep: current?.url) } }
    @Published var showInfo = false { didSet { if showInfo { loadInfo() } } }
    @Published private(set) var info: ImageFiles.Info?
    @Published private(set) var currentInfo: ImageFiles.Info?
    @Published private(set) var zoomPercent = 100
    @Published private(set) var compareURL: URL?
    @Published private(set) var isSlideshow = false
    @Published var isFullScreen = false
    @Published private(set) var sort = ImageSort()

    // 왼쪽 폴더 목록
    @Published private(set) var expanded: Set<String> = []
    @Published private(set) var counts: [String: Int] = [:]
    private var childrenCache: [String: [URL]] = [:]

    private var rotation = 0
    private var loadToken = 0
    private var cache: [URL: (image: NSImage, pixels: CGSize)] = [:]
    private var cacheOrder: [URL] = []
    private var slideshowTimer: Timer?
    private let loadQueue = DispatchQueue(label: "epp.viewer.load", qos: .userInitiated)

    init(settings: ViewerSettings) {
        self.settings = settings
        stage.onZoomChange = { [weak self] value in self?.zoomPercent = Int((value * 100).rounded()) }
        stage.background = settings.background.color
    }

    var current: ImageFile? { index.flatMap { files.indices.contains($0) ? files[$0] : nil } }

    // MARK: 폴더

    /// 폴더를 열고 `select`(없으면 첫 이미지)를 보여 준다.
    func open(folder: URL, select: URL? = nil) {
        let folder = folder.standardizedFileURL
        stopSlideshow()
        self.folder = folder
        sort = settings.sort(for: folder)
        settings.lastFolder = folder.path
        reveal(folder)
        reload(keep: select)
        settings.rememberOpened(folder)
        if settings.clearQuarantine {
            DispatchQueue.global(qos: .utility).async {
                let cleared = ImageFiles.clearQuarantine(in: folder)
                if cleared > 0 { EppLog.write("이미지 보기", "조심할 파일 표시 지움: \(cleared)개") }
            }
        }
        if current == nil, select != nil { showStarredOnly = false }
    }

    /// 파일 하나를 연다(Finder에서 열기, 빠른 검색): 그 폴더를 열고 그 이미지를 보여 준다.
    func open(file: URL) {
        open(folder: file.deletingLastPathComponent(), select: file.standardizedFileURL)
    }

    /// 폴더를 다시 읽는다(창으로 돌아올 때, 지운 뒤). 보던 이미지는 그대로 둔다.
    func reload(keep: URL? = nil) {
        guard let folder else { return }
        let keepURL = keep ?? current?.url
        allFiles = ImageFiles.list(folder, sort: sort)
        starred = Set(allFiles.map(\.url).filter(ImageFiles.isStarred))
        counts[folder.path] = allFiles.count
        applyFilter(keep: keepURL)
    }

    private func applyFilter(keep: URL?) {
        files = showStarredOnly ? allFiles.filter { starred.contains($0.url) } : allFiles
        if let keep, let i = files.firstIndex(where: { Self.samePath($0.url, keep) }) {
            select(i, force: true)
        } else if !files.isEmpty {
            select(min(index ?? 0, files.count - 1), force: true)
        } else {
            index = nil
            stage.show(nil, pixelSize: .zero, message: emptyMessage)
            stage.showCompare(left: nil, right: nil)
        }
    }

    /// 같은 파일인지(주소 꼴이 달라도: /private/var ↔ /var, 끝의 / 등)
    nonisolated static func samePath(_ a: URL, _ b: URL) -> Bool {
        a.resolvingSymlinksInPath().standardizedFileURL.path == b.resolvingSymlinksInPath().standardizedFileURL.path
    }

    private var emptyMessage: String {
        if folder == nil { return L("왼쪽에서 폴더를 고르세요") }
        return showStarredOnly ? L("별표한 이미지가 없어요") : L("이 폴더에는 이미지가 없어요")
    }

    func setSort(_ sort: ImageSort) {
        guard let folder else { return }
        self.sort = sort
        settings.setSort(sort, for: folder)
        reload()
    }

    // MARK: 넘기기

    func select(_ newIndex: Int, force: Bool = false) {
        guard files.indices.contains(newIndex) else { return }
        guard force || newIndex != index else { return }
        if index != nil, newIndex != index { settings.browseCount += 1 }
        index = newIndex
        rotation = 0
        settings.lastFile = files[newIndex].url.path
        showCurrent()
        preloadNeighbours()
        if showInfo { loadInfo() } else { info = nil }
        loadCurrentInfo()
    }

    func next() { step(1) }
    func previous() { step(-1) }

    private func step(_ delta: Int) {
        guard let index, !files.isEmpty else { return }
        let target = index + delta
        if files.indices.contains(target) {
            select(target)
        } else if isSlideshow {
            select(0)
        } else {
            EppToast.show(delta > 0 ? L("마지막 이미지예요") : L("첫 이미지예요"), symbol: "photo.on.rectangle", place: toastPlace, duration: 1)
        }
    }

    func first() { if !files.isEmpty { select(0) } }
    func last() { if !files.isEmpty { select(files.count - 1) } }

    // MARK: 보여 주기

    private func showCurrent() {
        guard let file = current else { return }
        loadToken += 1
        let token = loadToken
        let turns = rotation
        if turns == 0, let hit = cache[file.url] {
            stage.show(hit.image, pixelSize: hit.pixels)
            updateCompare()
            return
        }
        // 다 읽기 전에는 작은 그림이라도 먼저 보여 준다.
        if let thumb = ThumbnailCache.shared.cached(file.url), turns == 0 {
            let info = currentInfo
            let pixels = CGSize(width: info?.pixelWidth ?? Int(thumb.size.width), height: info?.pixelHeight ?? Int(thumb.size.height))
            stage.show(thumb, pixelSize: pixels)
        }
        loadQueue.async { [weak self] in
            let loaded = Self.load(file.url, quarterTurns: turns)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, token == self.loadToken else { return }
                    if let loaded {
                        if turns == 0 { self.remember(file.url, loaded) }
                        self.stage.show(loaded.image, pixelSize: loaded.pixels)
                    } else {
                        self.stage.show(nil, pixelSize: .zero, message: L("이 이미지를 열지 못했어요"))
                    }
                    self.updateCompare()
                }
            }
        }
    }

    /// 화면에 보일 이미지와 픽셀 크기. 움직이는 GIF는 NSImage로 둬야 움직인다.
    nonisolated static func load(_ url: URL, quarterTurns: Int) -> (image: NSImage, pixels: CGSize)? {
        if quarterTurns == 0, ImageFiles.isAnimated(url), let image = NSImage(contentsOf: url),
           let rep = image.representations.first {
            return (image, CGSize(width: rep.pixelsWide, height: rep.pixelsHigh))
        }
        guard var cg = ImageFiles.fullImage(url) else { return nil }
        if quarterTurns != 0 { cg = ImageFiles.rotated(cg, quarterTurns: quarterTurns) }
        let pixels = CGSize(width: cg.width, height: cg.height)
        return (NSImage(cgImage: cg, size: pixels), pixels)
    }

    private func remember(_ url: URL, _ loaded: (image: NSImage, pixels: CGSize)) {
        cache[url] = loaded
        cacheOrder.removeAll { $0 == url }
        cacheOrder.append(url)
        while cacheOrder.count > 5 { cache[cacheOrder.removeFirst()] = nil }
    }

    /// 다음·이전 이미지를 미리 읽어 두면 넘길 때 바로 보인다.
    private func preloadNeighbours() {
        guard let index else { return }
        for i in [index + 1, index - 1] where files.indices.contains(i) {
            let url = files[i].url
            guard cache[url] == nil else { continue }
            loadQueue.async { [weak self] in
                guard let loaded = Self.load(url, quarterTurns: 0) else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.remember(url, loaded) } }
            }
        }
    }

    func rotate(clockwise: Bool = true) {
        guard current != nil else { return }
        rotation += clockwise ? 1 : -1
        showCurrent()
    }

    func applyBackground() { stage.background = settings.background.color }

    // MARK: 정보

    private func loadCurrentInfo() {
        guard let url = current?.url else { currentInfo = nil; return }
        currentInfo = ImageFiles.info(url)
    }

    private func loadInfo() {
        guard let url = current?.url else { info = nil; return }
        info = ImageFiles.info(url)
    }

    // MARK: 별표·휴지통·복사

    func toggleStar() {
        guard let url = current?.url else { return }
        let on = !starred.contains(url)
        guard ImageFiles.setStarred(on, url) else {
            EppToast.show(L("별표를 붙이지 못했어요"), symbol: "star.slash")
            return
        }
        if on { starred.insert(url) } else { starred.remove(url) }
        EppToast.show(on ? L("별표했어요") : L("별표를 뺐어요"), symbol: on ? "star.fill" : "star", place: toastPlace, duration: 0.8)
        if showStarredOnly, !on { applyFilter(keep: nil) }
    }

    /// 휴지통으로 보낸다(되돌릴 수 있게 알림에 "되돌리기").
    func trashCurrent() {
        guard let file = current else { return }
        let position = index ?? 0
        NSWorkspace.shared.recycle([file.url]) { [weak self] moved, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                if error != nil {
                    EppToast.show(L("휴지통으로 보내지 못했어요"), symbol: "trash.slash")
                    return
                }
                ThumbnailCache.shared.forget(file.url)
                self.cache[file.url] = nil
                if self.compareURL == file.url { self.compareURL = nil }
                self.reload(keep: nil)
                if !self.files.isEmpty { self.select(min(position, self.files.count - 1), force: true) }
                let trashed = moved[file.url]
                EppToast.show(L("휴지통으로 보냈어요 · %@", file.name), symbol: "trash",
                              action: trashed.map { trashed in (L("되돌리기"), { [weak self] in
                                  do {
                                      try FileManager.default.moveItem(at: trashed, to: file.url)
                                      self?.reload(keep: file.url)
                                  } catch {
                                      EppToast.show(L("되돌리지 못했어요"), symbol: "exclamationmark.triangle")
                                  }
                              }) })
            }
        }
    }

    /// ⌘C: 이미지와 파일을 함께 복사한다(이미지를 받는 앱은 이미지, Finder는 파일).
    func copyCurrent() {
        guard let file = current, let image = NSImage(contentsOf: file.url) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([file.url as NSURL, image])
        EppToast.show(L("복사했어요 · ⌘V로 붙여 넣기"), symbol: "doc.on.doc", place: toastPlace, duration: 1)
    }

    func revealInFinder() {
        if let url = current?.url {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else if let folder {
            NSWorkspace.shared.open(folder)
        }
    }

    func openInDefaultApp() {
        guard let url = current?.url else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: 다른 기능과 잇기

    func annotateCurrent() {
        guard let url = current?.url else { return }
        stopSlideshow()
        _ = send(.annotateImage(url))
    }

    func pinCurrent() {
        guard let url = current?.url else { return }
        _ = send(.pinImage(url))
    }

    // MARK: 비교

    /// C: 지금 이미지를 왼쪽에 고정하고, 넘기는 이미지를 오른쪽에 나란히 본다. 다시 누르면 끝낸다.
    func toggleCompare() {
        if compareURL != nil {
            compareURL = nil
            stage.showCompare(left: nil, right: nil)
            stage.zoomToFit()
            return
        }
        guard let url = current?.url else { return }
        compareURL = url
        EppToast.show(L("비교: ← →로 다른 이미지를 고르면 나란히 보여요 · C로 끝내기"), symbol: "rectangle.split.2x1", place: toastPlace)
        updateCompare()
    }

    private func updateCompare() {
        guard let compareURL else { return }
        let left = cache[compareURL]?.image ?? NSImage(contentsOf: compareURL)
        let right = current.flatMap { cache[$0.url]?.image ?? NSImage(contentsOf: $0.url) }
        stage.showCompare(left: left, right: right)
    }

    // MARK: 슬라이드쇼

    func toggleSlideshow() {
        isSlideshow ? stopSlideshow() : startSlideshow()
    }

    func startSlideshow() {
        guard files.count > 1 else { return }
        isSlideshow = true
        slideshowTimer?.invalidate()
        slideshowTimer = Timer.scheduledTimer(withTimeInterval: max(1, settings.slideshowSeconds), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.next() }
        }
        EppToast.show(L("슬라이드쇼 · Esc나 P로 멈추기"), symbol: "play.fill", place: toastPlace, duration: 1.2)
    }

    func stopSlideshow() {
        slideshowTimer?.invalidate()
        slideshowTimer = nil
        isSlideshow = false
    }

    // MARK: 왼쪽 폴더 목록

    struct FolderRow: Identifiable, Hashable {
        let path: String
        let title: String
        let symbol: String
        let depth: Int
        /// 사용자가 더한 즐겨찾기(뺄 수 있음)
        let removable: Bool
        var id: String { path }
    }

    /// 즐겨찾기(기본 + 더한 것)와 펼친 하위 폴더를 차례로 늘어놓은 줄. 지금 폴더가 어디에도 없으면 맨 위에 넣는다.
    var rows: [FolderRow] {
        var roots = ViewerPlaces.builtIn.map { ($0.path, $0.title, $0.symbol, false) }
        roots += settings.favorites.map { ($0, URL(fileURLWithPath: $0).lastPathComponent, "folder", true) }
        if let folder, !roots.contains(where: { folder.path == $0.0 || folder.path.hasPrefix($0.0 + "/") }) {
            roots.insert((folder.path, folder.lastPathComponent, "folder", false), at: 0)
        }
        var result: [FolderRow] = []
        func add(_ path: String, title: String, symbol: String, depth: Int, removable: Bool) {
            result.append(FolderRow(path: path, title: title, symbol: symbol, depth: depth, removable: removable))
            guard expanded.contains(path) else { return }
            for child in children(of: path) {
                add(child.path, title: child.lastPathComponent, symbol: "folder", depth: depth + 1, removable: false)
            }
        }
        for root in roots { add(root.0, title: root.1, symbol: root.2, depth: 0, removable: root.3) }
        return result
    }

    func children(of path: String) -> [URL] {
        if let cached = childrenCache[path] { return cached }
        let list = ImageFiles.subfolders(URL(fileURLWithPath: path))
        childrenCache[path] = list
        return list
    }

    func hasChildren(_ path: String) -> Bool { !children(of: path).isEmpty }

    func toggleExpanded(_ path: String) {
        if expanded.contains(path) { expanded.remove(path) } else { childrenCache[path] = nil; expanded.insert(path) }
    }

    /// 지금 폴더가 보이도록 위 폴더들을 펼친다.
    private func reveal(_ folder: URL) {
        let roots = ViewerPlaces.builtIn.map(\.path) + settings.favorites
        guard let root = roots.filter({ folder.path.hasPrefix($0 + "/") }).max(by: { $0.count < $1.count }) else { return }
        var path = folder.deletingLastPathComponent().path
        while path.count >= root.count {
            expanded.insert(path)
            path = (path as NSString).deletingLastPathComponent
        }
    }

    /// 목록 옆 숫자. 처음 보일 때 한 번 센다.
    func loadCount(_ path: String) {
        guard counts[path] == nil else { return }
        counts[path] = -1
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let count = ImageFiles.count(URL(fileURLWithPath: path))
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.counts[path] = count } }
        }
    }

    /// ↑ ↓: 목록에서 위·아래 폴더로
    func moveFolder(_ delta: Int) {
        let list = rows
        guard !list.isEmpty else { return }
        let currentIndex = folder.flatMap { f in list.firstIndex { $0.path == f.path } } ?? -1
        let target = min(max(currentIndex + delta, 0), list.count - 1)
        guard target != currentIndex else { return }
        open(folder: URL(fileURLWithPath: list[target].path))
    }

    func chooseFolderToAdd() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = L("즐겨찾기에 추가")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        settings.addFavorite(url)
        open(folder: url)
    }

    func chooseFolderToOpen() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image, .folder]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            open(folder: url)
        } else {
            open(file: url)
        }
    }

    /// 창을 닫을 때: 슬라이드쇼를 멈추고 읽어 둔 큰 이미지를 버린다.
    func windowClosed() {
        stopSlideshow()
        cache = [:]
        cacheOrder = []
    }
}
