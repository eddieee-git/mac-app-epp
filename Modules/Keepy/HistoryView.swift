import EppKit
import SwiftUI

struct HistoryView: View {
    static let size = CGSize(width: 460, height: 540)

    @ObservedObject var vm: PanelViewModel
    let onPick: ([ClipItem], Bool) -> Void
    @FocusState private var searchFocused: Bool

    var body: some View {
        let items = vm.visibleItems
        VStack(spacing: 0) {
            searchBar
            Divider()
            if items.isEmpty {
                emptyState
            } else {
                list(items)
            }
            Divider()
            footer(count: items.count)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .ignoresSafeArea()
        .onAppear { searchFocused = true }
        .onChange(of: vm.focusRequest) { searchFocused = true }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(L("클립보드 기록 검색"), text: $vm.query)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($searchFocused)
            if !vm.query.isEmpty {
                Button {
                    vm.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help(L("검색어 지우기"))
                .accessibilityLabel(L("검색어 지우기"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: vm.query.isEmpty ? "doc.on.clipboard" : "magnifyingglass")
                .font(.system(size: 28))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text(vm.query.isEmpty ? L("아직 복사한 항목이 없어요") : L("찾는 항목이 없어요"))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func list(_ items: [ClipItem]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        ClipRow(item: item, index: index,
                                isSelected: index == vm.selection, markNumber: vm.markNumber(item), store: vm.store)
                            .id(item.id)
                            .contentShape(Rectangle())
                            .onTapGesture { tap(item, at: index) }
                            .contextMenu {
                                Button(vm.copyOnly ? L("복사") : L("붙여 넣기")) { onPick([item], false) }
                                Button(vm.copyOnly ? L("서식 없이 복사") : L("서식 없이 붙여 넣기")) { onPick([item], true) }
                                Button(vm.markNumber(item) == nil ? L("여러 개 고르기에 넣기") : L("고르기에서 빼기")) {
                                    vm.toggleMark(at: index)
                                }
                                Divider()
                                if item.kind == .text, let makeSticky = vm.makeSticky {
                                    Button(L("스티커로 만들기")) { _ = makeSticky(item) }
                                }
                                Button(item.pinned ? L("고정 풀기") : L("고정")) { vm.store.togglePin(item.id) }
                                Button(L("삭제"), role: .destructive) { vm.delete(item) }
                            }
                    }
                }
                .padding(6)
            }
            .onChange(of: vm.selection) { _, newValue in
                guard items.indices.contains(newValue) else { return }
                proxy.scrollTo(items[newValue].id)
            }
        }
    }

    /// 누르기: ⌘ = 고르기 넣고 빼기, ⇧ = 이어서 고르기. 고른 게 있으면 그냥 눌러도 넣고 뺀다
    /// (실수로 하나만 붙여 넣어 고른 것을 잃지 않게). 없으면 예전처럼 바로 붙여 넣는다.
    private func tap(_ item: ClipItem, at index: Int) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.shift) {
            vm.markRange(to: index)
        } else if flags.contains(.command) || !vm.marked.isEmpty {
            vm.toggleMark(at: index)
        } else {
            vm.selection = index
            onPick([item], flags.contains(.option))
        }
    }

    private func footer(count: Int) -> some View {
        HStack(spacing: 12) {
            if let notice = vm.notice {
                Text(notice).foregroundStyle(.secondary)
            } else if !vm.marked.isEmpty {
                let picked = vm.markedItems
                Button {
                    onPick(picked, NSEvent.modifierFlags.contains(.option))
                } label: {
                    Text(vm.copyOnly ? L("%ld개 복사", picked.count) : L("%ld개 붙여 넣기", picked.count))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                hint("⌥↩", L("서식 없이"))
                hint("esc", L("고르기 취소"))
            } else {
                hint("↩", vm.copyOnly ? L("복사") : L("붙여 넣기"))
                hint("⌥↩", L("서식 없이"))
                hint("⌘P", L("고정"))
                hint("⌘⌫", L("삭제"))
                hint("⌘", L("클릭 여러 개"))
            }
            Spacer()
            Text(L("%ld개", count))
                .foregroundStyle(.tertiary)
        }
        .font(.system(size: 11))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 3) {
            Text(key).fontWeight(.semibold)
            Text(label)
        }
        .foregroundStyle(.secondary)
    }
}

struct ClipRow: View {
    let item: ClipItem
    let index: Int
    let isSelected: Bool
    /// 여러 개 고르기에서 몇 번째인지(고르지 않았으면 nil)
    let markNumber: Int?
    let store: HistoryStore

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        f.locale = Locale(identifier: EppLanguage.isKorean ? "ko_KR" : "en_US")
        return f
    }()

    var body: some View {
        HStack(spacing: 10) {
            leading
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 13))
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(spacing: 4) {
                    if let icon = IconCache.appIcon(bundleID: item.sourceBundleID) {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 12, height: 12)
                            .accessibilityHidden(true)
                    }
                    Text(subtitle)
                        .lineLimit(1)
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if item.pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .help(L("고정"))
                    .accessibilityLabel(L("고정"))
            }
            if let markNumber {
                Text("\(markNumber)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(minWidth: 18, minHeight: 18)
                    .background(Circle().fill(Color.accentColor))
                    .accessibilityLabel(L("%ld번째로 고름", markNumber))
            } else if index < 9 {
                Text("⌘\(index + 1)")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(isSelected ? Color.accentColor.opacity(0.22) : .clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(Color.accentColor.opacity(markNumber == nil ? 0 : 0.8), lineWidth: 1.5)
        )
        .help(item.tooltip)
    }

    @ViewBuilder
    private var leading: some View {
        switch item.kind {
        case .image:
            if let name = item.imageFile, let thumb = IconCache.thumbnail(key: name, data: { store.blobData(name) }) {
                Image(nsImage: thumb)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            } else {
                symbol("photo")
            }
        case .file:
            if let path = item.filePaths.first {
                Image(nsImage: IconCache.fileIcon(path: path))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                symbol("doc")
            }
        case .text:
            symbol(item.rtfFile == nil ? "text.alignleft" : "doc.richtext")
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 15))
            .foregroundStyle(.secondary)
            .frame(width: 32, height: 32)
            .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.5)))
    }

    private var subtitle: String {
        var parts: [String] = []
        if let app = item.sourceAppName { parts.append(app) }
        parts.append(Self.relative.localizedString(for: item.lastUsedAt, relativeTo: Date()))
        parts.append(item.summary)
        return parts.joined(separator: " · ")
    }
}
