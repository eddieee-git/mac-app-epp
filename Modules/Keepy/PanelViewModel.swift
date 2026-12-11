import Combine
import Foundation

@MainActor
final class PanelViewModel: ObservableObject {
    @Published var query = "" {
        didSet { if query != oldValue { selection = 0 } }
    }
    @Published var selection = 0
    /// 여러 개 고르기(⌘클릭·⇧클릭·⇧↑↓): 고른 차례대로. 비어 있으면 누르면 바로 붙여 넣는다.
    @Published private(set) var marked: [UUID] = []
    /// ⇧클릭으로 이어 고를 때의 시작 줄
    private var markAnchor: Int?
    /// 글 항목을 새 스티커로 만든다. 스티커 기능이 꺼져 있으면 false(메뉴에 안 보임 대신 알림).
    var makeSticky: ((ClipItem) -> Bool)?
    /// 값이 바뀌면 검색창에 다시 포커스를 준다.
    @Published private(set) var focusRequest = 0
    /// 아래 줄에 잠깐 보여 줄 알림 (예: 삭제했어요 · ⌘Z 되돌리기)
    @Published private(set) var notice: String?
    /// 앱 아이콘으로 열었을 때: 고르면 클립보드에 올리기만 한다(붙여 넣을 앞 앱이 없음).
    @Published var copyOnly = false

    let store: HistoryStore
    private var cancellable: AnyCancellable?
    private var noticeWork: DispatchWorkItem?

    init(store: HistoryStore) {
        self.store = store
        cancellable = store.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    /// 고정 항목을 먼저, 나머지는 최근 사용 순
    var visibleItems: [ClipItem] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let base = q.isEmpty ? store.items : store.items.filter { $0.matches(q) }
        return base.filter(\.pinned) + base.filter { !$0.pinned }
    }

    var selectedItem: ClipItem? {
        let items = visibleItems
        return items.indices.contains(selection) ? items[selection] : nil
    }

    /// 고른 항목(고른 차례). 검색으로 가려진 것도 넣는다.
    var markedItems: [ClipItem] {
        marked.compactMap { id in store.items.first { $0.id == id } }
    }

    /// 고른 줄이면 그 차례(1부터), 아니면 nil
    func markNumber(_ item: ClipItem) -> Int? {
        marked.firstIndex(of: item.id).map { $0 + 1 }
    }

    /// ⌘클릭: 그 줄을 고르거나 고르기를 푼다.
    func toggleMark(at index: Int) {
        let items = visibleItems
        guard items.indices.contains(index) else { return }
        selection = index
        markAnchor = index
        marked = Self.toggled(marked, items[index].id)
    }

    /// ⇧클릭: 시작 줄부터 그 줄까지 모두 고른다(이미 고른 것은 그대로).
    func markRange(to index: Int) {
        let items = visibleItems
        guard items.indices.contains(index) else { return }
        let ids = items.map(\.id)
        let anchor = min(markAnchor ?? selection, ids.count - 1)
        marked = Self.addingRange(marked, ids: ids, from: anchor, to: index)
        if markAnchor == nil { markAnchor = anchor }
        selection = index
    }

    /// ⇧↑ ⇧↓: 지금 줄과 옮겨 간 줄을 고른다.
    func extendMark(by delta: Int) {
        let items = visibleItems
        guard !items.isEmpty else { return }
        let target = min(max(selection + delta, 0), items.count - 1)
        marked = Self.addingRange(marked, ids: items.map(\.id), from: selection, to: target)
        markAnchor = markAnchor ?? selection
        selection = target
    }

    func clearMarks() {
        marked = []
        markAnchor = nil
    }

    static func toggled(_ marked: [UUID], _ id: UUID) -> [UUID] {
        marked.contains(id) ? marked.filter { $0 != id } : marked + [id]
    }

    /// from에서 to 쪽으로 차례대로 더한다. 이미 고른 것은 자리 그대로.
    static func addingRange(_ marked: [UUID], ids: [UUID], from: Int, to: Int) -> [UUID] {
        guard ids.indices.contains(from), ids.indices.contains(to) else { return marked }
        let range = from <= to ? Array(from...to) : Array((to...from).reversed())
        var result = marked
        for i in range where !result.contains(ids[i]) { result.append(ids[i]) }
        return result
    }

    func prepareForShow() {
        query = ""
        selection = 0
        clearMarks()
        notice = nil
        focusRequest += 1
    }

    func move(by delta: Int) {
        let count = visibleItems.count
        guard count > 0 else { return }
        selection = min(max(selection + delta, 0), count - 1)
    }

    func delete(_ item: ClipItem) {
        store.delete(item.id)
        marked.removeAll { $0 == item.id }
        selection = min(selection, max(visibleItems.count - 1, 0))
        show(L("삭제했어요 · ⌘Z 되돌리기"))
    }

    func deleteSelected() {
        if let item = selectedItem { delete(item) }
    }

    func undoDelete() {
        guard let item = store.undoDelete() else { return }
        if let index = visibleItems.firstIndex(where: { $0.id == item.id }) { selection = index }
        show(L("되돌렸어요"))
    }

    func togglePinSelected() {
        guard let item = selectedItem else { return }
        store.togglePin(item.id)
        if let index = visibleItems.firstIndex(where: { $0.id == item.id }) {
            selection = index
        }
    }

    private func show(_ text: String) {
        notice = text
        noticeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.notice = nil }
        }
        noticeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }
}
