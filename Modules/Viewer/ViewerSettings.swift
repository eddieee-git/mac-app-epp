import AppKit
import Combine
import EppKit

/// 이미지 보기 설정. Epp가 준 저장소(context.defaults)에 둔다.
@MainActor
final class ViewerSettings: ObservableObject {
    private let defaults: UserDefaults

    /// 큰 이미지 뒤 바탕
    enum Background: String, CaseIterable, Identifiable {
        case dark, light, window
        var id: String { rawValue }
        var title: String {
            switch self {
            case .dark: return L("어둡게")
            case .light: return L("밝게")
            case .window: return L("창 색")
            }
        }
        var color: NSColor {
            switch self {
            case .dark: return NSColor(white: 0.12, alpha: 1)
            case .light: return NSColor(white: 0.96, alpha: 1)
            case .window: return .windowBackgroundColor
            }
        }
    }

    /// 사용자가 더한 즐겨찾기 폴더(경로). 데스크톱·다운로드·사진은 늘 맨 위에 있다.
    @Published var favorites: [String] { didSet { defaults.set(favorites, forKey: "favorites") } }
    @Published var background: Background { didSet { defaults.set(background.rawValue, forKey: "background") } }
    /// 슬라이드쇼에서 한 장을 보여 주는 시간(초)
    @Published var slideshowSeconds: Double { didSet { defaults.set(slideshowSeconds, forKey: "slideshowSeconds") } }
    /// 이미지 보기로 연 폴더의 이미지에서 macOS "조심할 파일" 표시를 지운다(Finder 더블클릭으로 Epp가 열 수 있게). 기본 끔.
    @Published var clearQuarantine: Bool { didSet { defaults.set(clearQuarantine, forKey: "clearQuarantine") } }
    /// 이미지 보기로 연 적 있는 폴더(최근 50개). 표시 지우기가 켜져 있으면 여기에 새로 생긴 이미지도 1분마다 지운다.
    private(set) var openedFolders: [String] { didSet { defaults.set(openedFolders, forKey: "openedFolders") } }

    func rememberOpened(_ folder: URL) {
        let path = folder.standardizedFileURL.path
        openedFolders = [path] + openedFolders.filter { $0 != path }.prefix(49)
    }

    /// 표시를 지울 폴더: 늘 있는 곳·즐겨찾기·연 적 있는 폴더(바로 안만).
    var quarantineFolders: [URL] {
        var seen = Set<String>()
        return (ViewerPlaces.builtIn.map(\.path) + favorites + openedFolders)
            .filter { seen.insert($0).inserted }
            .map { URL(fileURLWithPath: $0) }
    }
    /// 이미지 보기 창을 여는 전역 단축키. 기본은 없음.
    @Published var openHotKey: KeyCombo? {
        didSet { defaults.set(openHotKey.flatMap { try? JSONEncoder().encode($0) }, forKey: "openHotKey") }
    }
    @Published var hotKeyFailed = false

    /// 폴더마다 고른 정렬(경로 → "<순서>|<asc/desc>")
    private var sortByFolder: [String: String] { didSet { defaults.set(sortByFolder, forKey: "sortByFolder") } }

    /// 마지막으로 보던 폴더와 파일. 다시 열면 여기서 이어서 본다.
    var lastFolder: String? {
        get { defaults.string(forKey: "lastFolder") }
        set { defaults.set(newValue, forKey: "lastFolder") }
    }
    var lastFile: String? {
        get { defaults.string(forKey: "lastFile") }
        set { defaults.set(newValue, forKey: "lastFile") }
    }

    /// 시작하기: 창을 연 적이 있는지, 넘겨 본 횟수
    var openedOnce: Bool {
        get { defaults.bool(forKey: "openedOnce") }
        set { defaults.set(newValue, forKey: "openedOnce"); objectWillChange.send() }
    }
    var browseCount: Int {
        get { defaults.integer(forKey: "browseCount") }
        set { defaults.set(newValue, forKey: "browseCount") }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        favorites = defaults.stringArray(forKey: "favorites") ?? []
        background = Background(rawValue: defaults.string(forKey: "background") ?? "") ?? .dark
        slideshowSeconds = defaults.object(forKey: "slideshowSeconds") as? Double ?? 3
        clearQuarantine = defaults.bool(forKey: "clearQuarantine")
        openedFolders = defaults.stringArray(forKey: "openedFolders") ?? []
        openHotKey = defaults.data(forKey: "openHotKey").flatMap { try? JSONDecoder().decode(KeyCombo.self, from: $0) }
        sortByFolder = defaults.dictionary(forKey: "sortByFolder") as? [String: String] ?? [:]
    }

    func sort(for folder: URL) -> ImageSort {
        sortByFolder[folder.standardizedFileURL.path].flatMap(ImageSort.init(storage:)) ?? ImageSort()
    }

    func setSort(_ sort: ImageSort, for folder: URL) {
        sortByFolder[folder.standardizedFileURL.path] = sort.storage
        objectWillChange.send()
    }

    func addFavorite(_ folder: URL) {
        let path = folder.standardizedFileURL.path
        guard !favorites.contains(path), !ViewerPlaces.builtIn.contains(where: { $0.path == path }) else { return }
        favorites.append(path)
    }

    func removeFavorite(_ path: String) {
        favorites.removeAll { $0 == path }
    }
}

/// 이미지 줄의 순서
struct ImageSort: Equatable {
    enum Key: String, CaseIterable, Identifiable {
        case name, created, modified, size, kind
        var id: String { rawValue }
        var title: String {
            switch self {
            case .name: return L("이름")
            case .created: return L("만든 날짜")
            case .modified: return L("고친 날짜")
            case .size: return L("크기")
            case .kind: return L("종류")
            }
        }
    }

    var key: Key = .name
    var ascending = true

    init(key: Key = .name, ascending: Bool = true) {
        self.key = key
        self.ascending = ascending
    }

    init?(storage: String) {
        let parts = storage.split(separator: "|")
        guard parts.count == 2, let key = Key(rawValue: String(parts[0])) else { return nil }
        self.key = key
        ascending = parts[1] == "asc"
    }

    var storage: String { key.rawValue + "|" + (ascending ? "asc" : "desc") }
}

/// 왼쪽 목록 맨 위에 늘 있는 폴더
enum ViewerPlaces {
    struct Place {
        let title: String
        let path: String
        let symbol: String
    }

    static var builtIn: [Place] {
        let fm = FileManager.default
        func dir(_ d: FileManager.SearchPathDirectory) -> String {
            fm.urls(for: d, in: .userDomainMask).first?.path ?? NSHomeDirectory()
        }
        return [
            Place(title: L("데스크톱"), path: dir(.desktopDirectory), symbol: "menubar.dock.rectangle"),
            Place(title: L("다운로드"), path: dir(.downloadsDirectory), symbol: "arrow.down.circle"),
            Place(title: L("사진"), path: dir(.picturesDirectory), symbol: "photo"),
            Place(title: L("문서"), path: dir(.documentDirectory), symbol: "doc"),
        ]
    }
}
