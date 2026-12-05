import AppKit
import Combine
import EppKit
import SwiftUI

/// 창 정리: 단축키로 앞에 있는 창을 화면 왼쪽·오른쪽 반, 3등분 자리로 보내거나 다른 화면으로 넘긴다.
/// 새로 만든 기능(원본 앱 없음). 손쉬운 사용 권한으로 다른 앱의 창 자리·크기를 바꾼다.
@MainActor
public final class SnapModule: NSObject, EppModule {
    public static let info = EppModuleInfo(
        id: "snap", storageName: "Snap", nameKo: "창 정리", nameEn: "Window Snap", symbol: "rectangle.split.3x1",
        summaryKo: "단축키로 창을 반·3등분 자리나 다른 화면으로 보내기",
        summaryEn: "Send windows to halves, thirds or another display with shortcuts"
    )

    public static var permissionNeeds: [EppPermissionNeed] {
        [EppPermissionNeed(.accessibility, required: true,
                           reasonKo: "다른 앱의 창 자리와 크기 바꾸기",
                           reasonEn: "Move and resize other apps' windows")]
    }

    private let context: EppContext
    private let settings: SnapSettings
    private var hotKeys: [HotKey] = []
    private var subscriptions: Set<AnyCancellable> = []

    public required init(context: EppContext) {
        self.context = context
        settings = SnapSettings(defaults: context.defaults)
        super.init()
    }

    public func start() {
        settings.$hotKeys
            .sink { [weak self] _ in DispatchQueue.main.async { self?.registerHotKeys() } }
            .store(in: &subscriptions)
    }

    public func stop() {
        subscriptions.removeAll()
        hotKeys.removeAll()
    }

    private func registerHotKeys() {
        hotKeys.removeAll()
        var failed: Set<SnapAction> = []
        for action in SnapAction.allCases {
            guard let combo = settings.combo(for: action) else { continue }
            if let key = HotKey(combo: combo, action: { [weak self] in MainActor.assumeIsolated { self?.perform(action) } }) {
                hotKeys.append(key)
            } else {
                failed.insert(action)
                EppLog.write("창 정리", "단축키를 등록하지 못함: \(action.title) \(combo.displayText)")
            }
        }
        if failed != settings.failed { settings.failed = failed }
    }

    func perform(_ action: SnapAction) {
        switch WindowMover.snap(action, cycles: settings.cycleHalves) {
        case nil:
            settings.usedOnce = true
        case .noPermission?:
            EppToast.show(L("창을 옮기려면 손쉬운 사용 권한이 필요해요"), symbol: "lock",
                          action: (L("권한 열기"), { [context] in context.openPermissions() }))
        case .noWindow?:
            EppToast.show(L("옮길 창이 없어요"), symbol: Self.info.symbol)
        case .notMovable?:
            EppToast.show(L("이 창은 옮길 수 없어요"), symbol: Self.info.symbol)
        case .oneDisplay?:
            EppToast.show(L("연결된 화면이 하나예요"), symbol: "display")
        }
    }

    // MARK: 메뉴

    /// Epp 메뉴의 "창 정리 ▸": 동작마다 한 줄. 메뉴바 메뉴는 앞의 앱을 바꾸지 않아서 그 앱의 창이 옮겨진다.
    public func fillMenu(_ menu: NSMenu) {
        for action in SnapAction.allCases {
            if action == .leftThird || action == .nextDisplay { menu.addItem(.separator()) }
            let item = NSMenuItem(title: action.title, action: #selector(menuPerform(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action.rawValue
            item.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil)
            if let combo = settings.combo(for: action) {
                item.keyEquivalent = combo.menuKey
                item.keyEquivalentModifierMask = combo.menuModifiers
                if combo.menuKey.isEmpty { item.toolTip = combo.displayText }
            }
            menu.addItem(item)
        }
    }

    @objc private func menuPerform(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let action = SnapAction(rawValue: raw) else { return }
        // 메뉴가 닫힌 뒤에 옮긴다.
        DispatchQueue.main.async { self.perform(action) }
    }

    // MARK: Epp

    public func settingsTabs() -> [EppSettingsTab] {
        [
            EppSettingsTab("general", L("일반"), keywords: [L("반을 다시 누르면 ⅓ · ⅔로"), L("다른 화면으로")]) {
                SnapGeneralTab(settings: settings)
            },
            EppSettingsTab("shortcuts", L("단축키"), keywords: SnapAction.allCases.map(\.title) + [L("전역 단축키")]) {
                SnapShortcutsTab(settings: settings)
            },
        ]
    }

    public func makeGettingStarted() -> AnyView? {
        AnyView(SnapGettingStarted(settings: settings, openPermissions: context.openPermissions))
    }

    public func globalShortcuts() -> [EppShortcutInfo] {
        SnapAction.allCases.compactMap { action in
            settings.combo(for: action).map { EppShortcutInfo(title: action.title, keys: $0.displayText) }
        }
    }

    /// 빠른 검색 명령: "창" → 왼쪽 반 등
    public func commands(_ query: EppSearchQuery) -> [EppSearchResult] {
        guard query.matchesCommand(L("창 정리"), L("창"), "window", "snap") else { return [] }
        return SnapAction.allCases.map { action in
            EppSearchResult(id: "snap.cmd." + action.rawValue, title: action.title, symbol: action.symbol) { [weak self] in
                // 빠른 검색 창이 닫혀 앞의 앱이 돌아온 뒤에 옮긴다.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self?.perform(action) }
            }
        }
    }

    /// epp://snap/settings — 설정 열기(창을 옮기는 명령은 주소로 받지 않는다)
    public func handle(url: URL) {
        switch url.pathComponents.dropFirst().first ?? "settings" {
        case "settings": context.openSettings()
        default: EppLog.write("창 정리", "모르는 주소 명령 무시: \(url.path)")
        }
    }

    public static func runSelfTest() -> Bool { SnapSelfTest.run() }
}

// MARK: - 설정

struct SnapGeneralTab: View {
    @ObservedObject var settings: SnapSettings
    @ObservedObject private var permissions = EppPermissions.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $settings.cycleHalves) {
                    Text(L("반을 다시 누르면 ⅓ · ⅔로"))
                    Text(L("왼쪽 반을 한 번 더 누르면 왼쪽 ⅓, 또 누르면 ⅔, 또 누르면 다시 반이 돼요. 오른쪽도 같아요."))
                }
            } header: {
                Text(L("왼쪽 · 오른쪽 반"))
            }
            Section(L("다른 화면으로")) {
                Text(L("모니터가 여럿이면 창을 왼쪽·오른쪽 화면으로 넘겨요. 넘어간 화면에서도 같은 비율의 자리와 크기를 지켜요(반은 반으로, ⅓은 ⅓로). 끝 화면에서 더 가면 반대쪽 끝 화면으로 가요."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section {
                if !permissions.accessibility {
                    Label(L("손쉬운 사용 권한이 있어야 창을 옮겨요. Epp 설정 → 일반 → 권한에서 허용하세요."),
                          systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                Text(L("앞에 있는 앱의 창을 옮겨요. Epp 메뉴의 창 정리 ▸에서 골라도 돼요. 창 크기를 바꿀 수 없는 앱은 자리만 옮겨요."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct SnapShortcutsTab: View {
    @ObservedObject var settings: SnapSettings

    var body: some View {
        Form {
            Section {
                ForEach(SnapAction.allCases) { action in
                    EppShortcutRow(action.title,
                                   combo: Binding(get: { settings.combo(for: action) }, set: { settings.setCombo($0, for: action) }),
                                   defaultCombo: action.defaultCombo, failed: settings.failed.contains(action),
                                   validate: { combo in
                                       settings.owner(of: combo, except: action).map { L("%@에서 이미 써요", $0.title) }
                                   })
                }
            } header: {
                Text(L("전역 단축키"))
            } footer: {
                Text(EppShortcutText.footer).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// 설정 맨 위 시작하기 상자
struct SnapGettingStarted: View {
    @ObservedObject var settings: SnapSettings
    @ObservedObject private var permissions = EppPermissions.shared
    let openPermissions: () -> Void

    var body: some View {
        EppStepList([
            .init(L("손쉬운 사용 권한 허용하기"), done: permissions.accessibility, action: (L("권한 열기"), openPermissions)),
            .init(L("아무 창에서 ⌥⌘← 나 ⌥⌘→ 눌러 보기"), done: settings.usedOnce),
        ], footer: L("⌥⌘← →를 계속 누르면 ½ → ⅓ → ⅔로 바뀌어요. ⌃⌥⌘← →는 다른 모니터로 넘기고, ⌃⌥D · F · G는 왼쪽 · 가운데 · 오른쪽 ⅓이에요. 단축키 탭에서 모두 바꿀 수 있어요."))
    }
}
