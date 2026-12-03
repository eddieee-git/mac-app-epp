import AppKit
import Combine
import EppKit
import SwiftUI

/// 이미지 보기: 왼쪽 폴더, 위 이미지 줄, 아래 큰 이미지. 같은 폴더의 이미지를 ← →로 넘겨 본다.
/// 새로 만든 기능(옛 단독 앱 없음). 파일은 고치지 않는다(별표 태그·휴지통만 예외).
@MainActor
public final class ViewerModule: NSObject, EppModule {
    public static let info = EppModuleInfo(
        id: "viewer", storageName: "Viewer", nameKo: "이미지 보기", nameEn: "Image Viewer", symbol: "photo.on.rectangle.angled",
        summaryKo: "폴더의 이미지를 방향키로 넘겨 보기",
        summaryEn: "Browse a folder's images with the arrow keys"
    )

    private let context: EppContext
    private let settings: ViewerSettings
    private var window: ViewerWindowController?
    private var model: ViewerModel?
    private var hotKey: HotKey?
    private var subscriptions: Set<AnyCancellable> = []
    private var searchIndex: [ImageFile] = []
    private var indexTimer: Timer?
    private var quarantineTimer: Timer?

    public required init(context: EppContext) {
        self.context = context
        settings = ViewerSettings(defaults: context.defaults)
        super.init()
    }

    public func start() {
        settings.$openHotKey
            .sink { [weak self] combo in
                // 값이 저장된 뒤에 등록한다.
                DispatchQueue.main.async { self?.registerHotKey(combo) }
            }
            .store(in: &subscriptions)
        // 빠른 검색용 파일 이름 목록. 켜자마자 디스크를 쓰지 않게 조금 있다가, 그다음은 10분마다.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.rebuildSearchIndex() }
        indexTimer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuildSearchIndex() }
        }
        // 표시 지우기가 켜져 있으면 1분마다 늘 있는 곳·즐겨찾기·연 적 있는 폴더의 새 이미지에서 표시를 지운다.
        quarantineTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.clearQuarantineNow() }
        }
        settings.$clearQuarantine
            .dropFirst()
            .filter { $0 }
            .sink { [weak self] _ in DispatchQueue.main.async { self?.clearQuarantineNow() } }
            .store(in: &subscriptions)
        // -debugViewerFolder <경로> : 시험용으로 그 폴더를 바로 연다.
        if let path = UserDefaults.standard.string(forKey: "debugViewerFolder") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.openWindow(folder: URL(fileURLWithPath: path))
            }
        }
    }

    public func stop() {
        subscriptions.removeAll()
        hotKey = nil
        indexTimer?.invalidate()
        indexTimer = nil
        quarantineTimer?.invalidate()
        quarantineTimer = nil
        window?.close()
        window = nil
        model?.windowClosed()
        model = nil
    }

    private func registerHotKey(_ combo: KeyCombo?) {
        hotKey = nil
        guard let combo else { settings.hotKeyFailed = false; return }
        hotKey = HotKey(combo: combo) { [weak self] in MainActor.assumeIsolated { self?.openWindow() } }
        settings.hotKeyFailed = hotKey == nil
    }

    // MARK: 창

    private func makeWindow() -> ViewerWindowController {
        if let window { return window }
        let model = ViewerModel(settings: settings)
        model.send = { [context] request in context.send(request) }
        self.model = model
        let controller = ViewerWindowController(model: model)
        window = controller
        return controller
    }

    /// 창을 연다. 폴더를 주지 않으면 마지막으로 보던 곳에서 이어서 본다.
    func openWindow(folder: URL? = nil, file: URL? = nil) {
        let controller = makeWindow()
        let model = controller.model
        if let file {
            model.open(file: file)
        } else if let folder {
            model.open(folder: folder)
        } else if model.folder == nil {
            if let last = settings.lastFolder, FileManager.default.fileExists(atPath: last) {
                model.open(folder: URL(fileURLWithPath: last), select: settings.lastFile.map { URL(fileURLWithPath: $0) })
            } else if let pictures = ViewerPlaces.builtIn.first(where: { $0.symbol == "photo" }) {
                model.open(folder: URL(fileURLWithPath: pictures.path))
            }
        }
        settings.openedOnce = true
        controller.show()
    }

    @objc private func openFromMenu() { openWindow() }

    @objc private func chooseFromMenu() {
        openWindow()
        model?.chooseFolderToOpen()
    }

    // MARK: 메뉴

    /// Epp 메뉴의 "이미지 보기 ▸": 열기 → 폴더나 이미지 고르기
    public func fillMenu(_ menu: NSMenu) {
        let open = NSMenuItem(title: L("이미지 보기 열기…"), action: #selector(openFromMenu), keyEquivalent: "")
        open.target = self
        if let combo = settings.openHotKey {
            open.keyEquivalent = combo.menuKey
            open.keyEquivalentModifierMask = combo.menuModifiers
        }
        menu.addItem(open)
        let choose = NSMenuItem(title: L("폴더나 이미지 열기…"), action: #selector(chooseFromMenu), keyEquivalent: "")
        choose.target = self
        menu.addItem(choose)
    }

    // MARK: Epp

    public func settingsTabs() -> [EppSettingsTab] { ViewerSettingsTabs.tabs(settings: settings) }

    public func makeGettingStarted() -> AnyView? {
        AnyView(ViewerGettingStarted(settings: settings, open: { [weak self] in self?.openWindow() }))
    }

    public func globalShortcuts() -> [EppShortcutInfo] {
        settings.openHotKey.map { [EppShortcutInfo(title: L("이미지 보기 열기"), keys: $0.displayText)] } ?? []
    }

    /// 다른 기능이나 Finder가 보낸 이미지 열기
    public func handle(request: EppRequest) -> Bool {
        switch request {
        case .openImage(let url):
            guard ImageFiles.isImage(url) || (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else {
                return false
            }
            if ImageFiles.isImage(url) { openWindow(file: url) } else { openWindow(folder: url) }
            return true
        default:
            return false
        }
    }

    /// epp://viewer/show — 창 열기
    public func handle(url: URL) {
        switch url.pathComponents.dropFirst().first ?? "show" {
        case "show": openWindow()
        default: EppLog.write("이미지 보기", "모르는 주소 명령 무시: \(url.path)")
        }
    }

    /// 빠른 검색 명령: "이미지" → 이미지 보기 열기
    public func commands(_ query: EppSearchQuery) -> [EppSearchResult] {
        guard query.matchesCommand(L("이미지 보기"), L("이미지"), L("사진"), "image", "photo", "viewer") else { return [] }
        return [
            EppSearchResult(id: "viewer.cmd.open", title: L("이미지 보기 열기…"), symbol: Self.info.symbol) { [weak self] in
                self?.openWindow()
            },
        ]
    }

    /// 빠른 검색: 즐겨찾기 폴더(한 단계 아래까지)의 이미지 파일 이름
    public func search(_ query: EppSearchQuery) -> [EppSearchResult] {
        searchIndex.filter { query.matches($0.name) }
            .sorted { $0.modified > $1.modified }
            .prefix(30)
            .map { file in
                EppSearchResult(id: "viewer." + file.url.path, title: file.name,
                                detail: file.url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                                symbol: "photo", date: file.modified) { [weak self] in
                    self?.openWindow(file: file.url)
                }
            }
    }

    private func clearQuarantineNow() {
        guard settings.clearQuarantine else { return }
        let folders = settings.quarantineFolders
        DispatchQueue.global(qos: .utility).async {
            let cleared = folders.reduce(0) { $0 + ImageFiles.clearQuarantine(in: $1) }
            if cleared > 0 { EppLog.write("이미지 보기", "조심할 파일 표시 지움: \(cleared)개") }
        }
    }

    private func rebuildSearchIndex() {
        let roots = ViewerPlaces.builtIn.map(\.path) + settings.favorites
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var found: [ImageFile] = []
            for root in roots {
                let url = URL(fileURLWithPath: root)
                found += ImageFiles.list(url, sort: ImageSort())
                for child in ImageFiles.subfolders(url).prefix(100) {
                    found += ImageFiles.list(child, sort: ImageSort())
                    if found.count > 20000 { break }
                }
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.searchIndex = found } }
        }
    }

    public static func runSelfTest() -> Bool { ViewerSelfTest.run() }
}

// MARK: - 설정

enum ViewerSettingsTabs {
    @MainActor
    static func tabs(settings: ViewerSettings) -> [EppSettingsTab] {
        [
            EppSettingsTab("general", L("일반"), keywords: [L("바탕"), L("슬라이드쇼"), L("즐겨찾기 폴더"), L("Finder에서 열기"), L("Finder에서 열리지 않을 때"), L("Finder에서도 열리게 표시 지우기")]) {
                ViewerGeneralTab(settings: settings)
            },
            EppSettingsTab("shortcuts", L("단축키"), keywords: [L("이미지 보기 열기"), L("창 안에서")]) {
                ViewerShortcutsTab(settings: settings)
            },
        ]
    }
}

struct ViewerGeneralTab: View {
    @ObservedObject var settings: ViewerSettings

    var body: some View {
        Form {
            Section(L("보기")) {
                Picker(L("바탕"), selection: $settings.background) {
                    ForEach(ViewerSettings.Background.allCases) { Text($0.title).tag($0) }
                }
                LabeledContent(L("슬라이드쇼")) {
                    Stepper(L("%ld초마다 넘기기", Int(settings.slideshowSeconds)), value: $settings.slideshowSeconds, in: 1...60, step: 1)
                }
            }
            Section {
                ForEach(ViewerPlaces.builtIn, id: \.path) { place in
                    Label(place.title, systemImage: place.symbol).foregroundStyle(.secondary)
                }
                ForEach(settings.favorites, id: \.self) { path in
                    HStack {
                        Label(path.replacingOccurrences(of: NSHomeDirectory(), with: "~"), systemImage: "folder")
                        Spacer()
                        Button(L("빼기")) { settings.removeFavorite(path) }
                    }
                }
                Button(L("폴더 추가…")) {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.prompt = L("즐겨찾기에 추가")
                    if panel.runModal() == .OK, let url = panel.url { settings.addFavorite(url) }
                }
            } header: {
                Text(L("즐겨찾기 폴더"))
            } footer: {
                Text(L("데스크톱·다운로드·사진·문서는 늘 있어요. 빠른 검색(⌃⌥E)은 즐겨찾기 폴더와 그 한 단계 아래 폴더의 이미지 이름을 찾아요."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Finder에서 열기")) {
                Text(L("Finder에서 이미지를 오른쪽 클릭 → 다음으로 열기 → Epp를 고르면 그 폴더가 열리고 그 이미지부터 보여요. Dock의 Epp 아이콘에 끌어다 놓아도 돼요."))
                    .font(.caption).foregroundStyle(.secondary)
                Text(L("데스크톱·다운로드·문서 폴더를 처음 열 때 macOS가 접근을 물어요. 허용을 누르세요."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Finder에서 열리지 않을 때")) {
                Label(L("“Apple이 확인할 수 없어 열지 않았다”는 창이 나오면 휴지통으로 이동이 아니라 완료를 누르세요. 파일은 괜찮아요."),
                      systemImage: "exclamationmark.triangle")
                    .font(.caption)
                Text(L("미리보기에서 저장했거나 인터넷·메신저로 받은 이미지에는 macOS가 표시를 붙여요. Epp는 Apple 공증이 없어서, 표시가 붙은 파일은 Finder가 Epp에 넘겨주지 않아요."))
                    .font(.caption).foregroundStyle(.secondary)
                Text(L("이미지 보기 안에서 폴더나 이미지 열기…(⌘O)나 폴더 추가…로 그 폴더를 열면 막히지 않아요. Epp가 직접 읽기 때문이에요."))
                    .font(.caption).foregroundStyle(.secondary)
                Toggle(L("Finder에서도 열리게 표시 지우기"), isOn: $settings.clearQuarantine)
                Text(L("켜면 데스크톱·다운로드·사진·문서, 즐겨찾기 폴더, 이미지 보기로 연 적 있는 폴더(최근 50개)의 이미지에서 macOS 표시를 지워요(1분마다). 그 뒤로는 Finder에서 더블클릭해도 Epp로 열려요. 이미지 파일만 지우고 앱·문서 등 다른 파일은 건드리지 않아요."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct ViewerShortcutsTab: View {
    @ObservedObject var settings: ViewerSettings

    private var keys: [(String, String)] { [
        ("← →", L("이전 · 다음 이미지")),
        ("↑ ↓", L("위 · 아래 폴더")),
        ("Home End", L("첫 · 마지막 이미지")),
        ("Space", L("크게 보기(전체 화면)")),
        ("+ − 0 9", L("확대 · 축소 · 실제 크기 · 창에 맞추기")),
        ("R  ⇧R", L("오른쪽 · 왼쪽으로 돌려 보기")),
        ("S", L("별표")),
        ("I", L("정보")),
        ("C", L("나란히 비교")),
        ("P", L("슬라이드쇼")),
        ("E", L("캡처로 표시하기")),
        ("T", L("화면에 띄우기")),
        ("↩", L("기본 앱으로 열기")),
        ("⌘C", L("복사")),
        ("⌘R", L("Finder에서 보기")),
        ("⌘O", L("폴더나 이미지 열기")),
        ("⌘⌫", L("휴지통으로 보내기")),
        ("Esc", L("슬라이드쇼·비교·크게 보기 끝내기")),
    ] }

    var body: some View {
        Form {
            Section {
                EppShortcutRow(L("이미지 보기 열기"), combo: $settings.openHotKey, defaultCombo: nil, failed: settings.hotKeyFailed)
            } header: {
                Text(L("전역 단축키"))
            } footer: {
                Text(EppShortcutText.footer).font(.caption).foregroundStyle(.secondary)
            }
            Section(L("창 안에서")) {
                ForEach(keys, id: \.0) { key, title in
                    LabeledContent(title) { Text(key).monospaced().foregroundStyle(.secondary) }
                }
            }
        }
    }
}

/// 설정 맨 위 시작하기 상자
struct ViewerGettingStarted: View {
    @ObservedObject var settings: ViewerSettings
    let open: () -> Void
    @State private var browsed = 0
    private let poll = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        EppStepList([
            .init(L("이미지 보기 열기"), done: settings.openedOnce, action: (L("열기"), open)),
            .init(L("왼쪽에서 폴더를 고르고 ← →로 넘겨 보기"), done: browsed >= 3),
            .init(L("자주 보는 폴더는 폴더 추가…로 즐겨찾기에 넣기"), done: !settings.favorites.isEmpty),
        ], footer: L("Finder에서 이미지를 오른쪽 클릭 → 다음으로 열기 → Epp로도 열 수 있어요. macOS가 막으면 이미지 보기 안에서 폴더나 이미지 열기…(⌘O)로 여세요."))
        .onAppear { browsed = settings.browseCount }
        .onReceive(poll) { _ in browsed = settings.browseCount }
    }
}
