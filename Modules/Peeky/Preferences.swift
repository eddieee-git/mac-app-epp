import Carbon
import Foundation

/// A set of menu bar items that gets its own Peeky icon in the menu bar.
struct ItemGroup: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var symbol: String
    /// nil이면 전체 설정을 따른다.
    var rowCount: Int?

    static let symbols = [
        "chevron.left.chevron.right", "square.grid.2x2", "star", "bolt", "wrench.and.screwdriver",
        "network", "speaker.wave.2", "bubble.left", "folder", "tray", "sparkles", "circle.hexagongrid",
    ]
}

/// 그룹 단축키에 쓰는 보조 키 묶음.
enum HotKeyModifiers: Int, CaseIterable, Identifiable {
    case controlOption, controlCommand, optionCommand, controlShift, off

    var id: Int { rawValue }

    var symbol: String {
        switch self {
        case .controlOption: return "⌃⌥"
        case .controlCommand: return "⌃⌘"
        case .optionCommand: return "⌥⌘"
        case .controlShift: return "⌃⇧"
        case .off: return ""
        }
    }

    var carbonFlags: UInt32 {
        switch self {
        case .controlOption: return UInt32(controlKey | optionKey)
        case .controlCommand: return UInt32(controlKey | cmdKey)
        case .optionCommand: return UInt32(optionKey | cmdKey)
        case .controlShift: return UInt32(controlKey | shiftKey)
        case .off: return 0
        }
    }

    var title: String { self == .off ? L("끔") : symbol }
}

@MainActor
final class Preferences: ObservableObject {
    /// PeekyModule이 시작할 때 Epp가 준 저장소로 만든 설정을 넣는다. 그 전에 쓰면 PeekyStorage로 만든다(예전에는 `Preferences!`).
    static var shared = Preferences(defaults: PeekyStorage.defaults)
    private let defaults: UserDefaults

    /// Groups, in the order their icons are created. Never empty.
    @Published var groups: [ItemGroup] {
        didSet { defaults.set(try? JSONEncoder().encode(groups), forKey: "groups") }
    }

    /// Which group each item belongs to. Items not listed here fall into the first group.
    @Published var assignments: [String: UUID] {
        didSet { defaults.set(try? JSONEncoder().encode(assignments), forKey: "assignments") }
    }

    /// Items the user turned off: they appear in no group.
    @Published var excludedIDs: Set<String> {
        didSet { defaults.set(Array(excludedIDs), forKey: "excludedIDs") }
    }

    /// 그룹 바에는 넣지 않고 ‹ › 왼쪽으로 숨기기만 하는 아이콘(「숨기기」).
    @Published var hiddenOnlyIDs: Set<String> {
        didSet { defaults.set(Array(hiddenOnlyIDs), forKey: "hiddenOnlyIDs") }
    }

    /// 사용자가 바에서 끌어 정한 순서. 여기 없는 항목은 메뉴바 순서대로 뒤에 온다.
    @Published var itemOrder: [String] {
        didSet { defaults.set(itemOrder, forKey: "itemOrder") }
    }

    /// Maximum width (points) of the scrollable strip before arrows/scrolling kick in.
    @Published var maxStripWidth: Double {
        didSet { defaults.set(maxStripWidth, forKey: "maxStripWidth") }
    }

    /// How many rows the bar uses (1–3); groups can override.
    @Published var rowCount: Int {
        didSet { defaults.set(rowCount, forKey: "rowCount") }
    }

    /// 구분선 왼쪽에 둔 항목을 메뉴바에서 실제로 숨긴다.
    @Published var hideInMenuBar: Bool {
        didSet { defaults.set(hideInMenuBar, forKey: "hideInMenuBar") }
    }

    /// 그룹 쓰기. 끄면 아이콘은 「보이기」·「숨기기」만 고르고, 그룹 아이콘·그룹 단축키가 없어진다.
    /// 그룹에 넣어 둔 아이콘은 그동안 「숨기기」로 다룬다(배정은 남겨서 다시 켜면 돌아온다).
    @Published var useGroups: Bool {
        didSet { defaults.set(useGroups, forKey: "useGroups") }
    }

    @Published var hotKeyModifiers: HotKeyModifiers {
        didSet { defaults.set(hotKeyModifiers.rawValue, forKey: "hotKeyModifiers") }
    }


    /// 고르지 않은 아이콘을 「보이기」로 다룰지. 0.3.2까지는 첫 그룹(「숨기기」)이었다.
    /// 그 전부터 쓰던 설정은 첫 전체 스캔 때 지금 아이콘들을 「숨기기 · 첫 그룹」으로 적어 둔 뒤 켠다.
    private(set) var newIconsVisible: Bool

    func adoptVisibleDefault(knownIDs: [String]) {
        guard !newIconsVisible else { return }
        if let first = groups.first?.id {
            var updated = assignments
            for id in knownIDs where !excludedIDs.contains(id) && updated[id] == nil { updated[id] = first }
            if updated != assignments { assignments = updated }
        }
        newIconsVisible = true
        defaults.set(true, forKey: "newIconsVisible")
    }

    var hasLaunchedBefore: Bool {
        get { defaults.bool(forKey: "hasLaunchedBefore") }
        set { defaults.set(newValue, forKey: "hasLaunchedBefore") }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let savedGroups = (defaults.data(forKey: "groups")).flatMap { try? JSONDecoder().decode([ItemGroup].self, from: $0) } ?? []
        let startGroups = savedGroups.isEmpty
            ? [ItemGroup(id: UUID(), name: L("기본"), symbol: ItemGroup.symbols[0])]
            : savedGroups
        groups = startGroups
        // 처음 만든 기본 그룹도 저장한다. 안 하면 켤 때마다 새 그룹(새 id)이 생겨 메뉴바 자리 기록이 쌓인다.
        if savedGroups.isEmpty { defaults.set(try? JSONEncoder().encode(startGroups), forKey: "groups") }
        assignments = (defaults.data(forKey: "assignments"))
            .flatMap { try? JSONDecoder().decode([String: UUID].self, from: $0) } ?? [:]
        excludedIDs = Set(defaults.stringArray(forKey: "excludedIDs") ?? [])
        hiddenOnlyIDs = Set(defaults.stringArray(forKey: "hiddenOnlyIDs") ?? [])
        itemOrder = defaults.stringArray(forKey: "itemOrder") ?? []
        maxStripWidth = defaults.object(forKey: "maxStripWidth") as? Double ?? 320
        rowCount = min(3, max(1, defaults.object(forKey: "rowCount") as? Int ?? 1))
        hideInMenuBar = defaults.object(forKey: "hideInMenuBar") as? Bool ?? false
        useGroups = defaults.object(forKey: "useGroups") as? Bool ?? true
        hotKeyModifiers = HotKeyModifiers(rawValue: defaults.object(forKey: "hotKeyModifiers") as? Int ?? 0) ?? .controlOption
        // 처음 설치했으면 바로 새 방식. 예전부터 쓰던 Mac은 첫 스캔에서 옮겨 적는다.
        newIconsVisible = defaults.object(forKey: "newIconsVisible") as? Bool
            ?? !defaults.bool(forKey: "hasLaunchedBefore")
    }

    // MARK: Groups

    /// The group an item shows in, or nil when the user turned it off.
    func group(for itemID: String) -> UUID? {
        guard !excludedIDs.contains(itemID) else { return nil }
        if let g = assignments[itemID], groups.contains(where: { $0.id == g }) { return g }
        // 지운 그룹에 있던 아이콘은 첫 그룹으로. 아직 고르지 않은 새 아이콘은 「보이기」.
        if assignments[itemID] != nil || !newIconsVisible { return groups.first?.id }
        return nil
    }

    /// 아이콘 하나를 어디에 둘지: 메뉴바에 그대로 / 그룹(메뉴바에서 빼고 그 그룹 바에 모음) / 숨기기(‹ › 왼쪽에 숨기기만).
    enum Placement: Hashable {
        case show
        case group(UUID)
        case hide
    }

    func placement(for itemID: String) -> Placement {
        if hiddenOnlyIDs.contains(itemID) { return .hide }
        guard let group = group(for: itemID) else { return .show }
        return useGroups ? .group(group) : .hide
    }

    /// 그룹을 쓸 때만 그룹 목록(그룹 아이콘·단축키·메뉴에 쓴다).
    var activeGroups: [ItemGroup] { useGroups ? groups : [] }

    func setPlacement(_ placement: Placement, for itemID: String) {
        switch placement {
        case .show:
            hiddenOnlyIDs.remove(itemID)
            assign(itemID, to: nil)
        case .group(let id):
            hiddenOnlyIDs.remove(itemID)
            assign(itemID, to: id)
        case .hide:
            assign(itemID, to: nil)
            hiddenOnlyIDs.insert(itemID)
        }
    }

    /// 메뉴바에서 빼야 하는지(그룹이든 숨기기든 ‹ › 왼쪽으로 간다).
    func wantsHidden(_ itemID: String) -> Bool {
        hiddenOnlyIDs.contains(itemID) || group(for: itemID) != nil
    }

    /// Puts an item into a group, or turns it off when `group` is nil.
    func assign(_ itemID: String, to group: UUID?) {
        if let group {
            excludedIDs.remove(itemID)
            assignments[itemID] = group
        } else {
            excludedIDs.insert(itemID)
        }
    }

    @discardableResult
    func addGroup() -> ItemGroup {
        let used = Set(groups.map(\.symbol))
        let symbol = ItemGroup.symbols.first { !used.contains($0) } ?? ItemGroup.symbols[0]
        let group = ItemGroup(id: UUID(), name: L("그룹 %ld", groups.count + 1), symbol: symbol)
        groups.append(group)
        return group
    }

    /// Removes a group; its items fall back to the first remaining group.
    func removeGroup(_ id: UUID) {
        guard groups.count > 1 else { return }
        groups.removeAll { $0.id == id }
        // 지운 그룹에 있던 아이콘은 남은 첫 그룹으로 옮긴다(예전에는 배정을 지워서 아이콘 바에서 빠졌다).
        let fallback = groups[0].id
        assignments = assignments.mapValues { $0 == id ? fallback : $0 }
    }

    func updateGroup(_ group: ItemGroup) {
        guard let i = groups.firstIndex(where: { $0.id == group.id }) else { return }
        groups[i] = group
    }

    func rowCount(for group: UUID?) -> Int {
        min(3, max(1, groups.first { $0.id == group }?.rowCount ?? rowCount))
    }

    // MARK: Order

    /// 바에서 끌어 놓은 결과를 저장한다. `ids`는 한 그룹 바의 새 순서.
    func setOrder(_ ids: [String]) {
        let moved = Set(ids)
        itemOrder = ids + itemOrder.filter { !moved.contains($0) }
    }

    /// 저장된 순서대로 정렬한다. 순서가 없는 항목은 원래(메뉴바) 순서를 지킨다.
    func ordered<T>(_ list: [T], id: (T) -> String) -> [T] {
        Self.ordered(list, by: itemOrder, id: id)
    }

    nonisolated static func ordered<T>(_ list: [T], by order: [String], id: (T) -> String) -> [T] {
        guard !order.isEmpty else { return list }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return list.enumerated()
            .sorted { a, b in
                let ra = rank[id(a.element)] ?? Int.max, rb = rank[id(b.element)] ?? Int.max
                return ra != rb ? ra < rb : a.offset < b.offset
            }
            .map(\.element)
    }
}
