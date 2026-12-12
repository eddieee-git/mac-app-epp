import AppKit
import Combine
import EppKit
import SwiftUI

/// 스크롤: 마우스 휠과 트랙패드의 스크롤 방향을 따로 정하고, 휠 한 칸에 움직일 줄 수를 정한다.
/// macOS는 "자연스러운 스크롤"을 마우스와 트랙패드에 한꺼번에 적용해서 따로 정할 수 없다. 그래서 스크롤 신호를 중간에서 바꾼다.
/// 새로 만든 기능(옛 단독 앱 없음).
@MainActor
public final class ScrollModule: NSObject, EppModule {
    public static let info = EppModuleInfo(
        id: "scroll", storageName: "Scroll", nameKo: "스크롤", nameEn: "Scroll", symbol: "computermouse",
        summaryKo: "마우스와 트랙패드의 스크롤 방향·줄 수를 따로 정하기",
        summaryEn: "Set scroll direction and speed separately for mouse and trackpad"
    )

    public static var permissionNeeds: [EppPermissionNeed] {
        [EppPermissionNeed(.accessibility, required: true,
                           reasonKo: "마우스·트랙패드의 스크롤 방향과 줄 수 바꾸기",
                           reasonEn: "Change scroll direction and lines for mouse and trackpad")]
    }

    private let context: EppContext
    private let settings: ScrollSettings
    private var tap: ScrollTap?
    private var retryTimer: Timer?
    private var subscriptions: Set<AnyCancellable> = []
    private var systemObserver: NSObjectProtocol?

    public required init(context: EppContext) {
        self.context = context
        settings = ScrollSettings(defaults: context.defaults)
        super.init()
    }

    public func start() {
        let tap = ScrollTap(rule: settings.rule, systemNatural: settings.systemNatural)
        tap.onSource = { [weak self] source in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.settings.lastSource = source } }
        }
        self.tap = tap
        settings.objectWillChange
            .sink { [weak self] in DispatchQueue.main.async { self?.applySettings() } }
            .store(in: &subscriptions)
        // macOS 설정에서 자연스러운 스크롤을 바꾸면 알려 준다.
        systemObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("SwipeScrollDirectionDidChangeNotification"), object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.settings.refreshSystem() } }
        startTap()
        // 권한이 없으면 처리기를 만들 수 없다. 허용할 때까지 가끔 다시 해 본다. 자연스러운 스크롤 값도 같이 다시 읽는다.
        retryTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.settings.refreshSystem()
                if self?.tap?.isRunning == false { self?.startTap() }
            }
        }
    }

    public func stop() {
        retryTimer?.invalidate()
        retryTimer = nil
        subscriptions.removeAll()
        if let systemObserver { DistributedNotificationCenter.default().removeObserver(systemObserver) }
        systemObserver = nil
        tap?.stop()
        tap = nil
    }

    private func startTap() {
        guard let tap, !tap.isRunning else { return }
        if tap.start() {
            EppLog.write("스크롤", "스크롤 바꾸기 시작")
        }
    }

    private func applySettings() {
        tap?.rule = settings.rule
        tap?.systemNatural = settings.systemNatural
    }

    // MARK: 메뉴

    /// Epp 메뉴의 "스크롤 ▸": 마우스 휠·트랙패드를 Windows식으로(켬/끔)
    public func fillMenu(_ menu: NSMenu) {
        if tap?.isRunning != true {
            let need = NSMenuItem(title: L("손쉬운 사용 권한이 필요해요"), action: #selector(openPermissions), keyEquivalent: "")
            need.target = self
            menu.addItem(need)
        }
        let wheel = NSMenuItem(title: L("마우스 휠을 Windows식으로"), action: #selector(toggleWheel), keyEquivalent: "")
        wheel.target = self
        wheel.state = settings.wheelStyle == .windows ? .on : .off
        menu.addItem(wheel)
        // 휠 한 칸에 움직일 줄 수(설정 일반과 같은 값).
        let lines = NSMenuItem(title: L("휠 한 칸에"), action: nil, keyEquivalent: "")
        let choices = NSMenu()
        for n in ScrollSettings.lineChoices {
            let item = NSMenuItem(title: n == 0 ? L("macOS 그대로") : L("%ld줄", n), action: #selector(chooseLines(_:)), keyEquivalent: "")
            item.target = self
            item.tag = n
            item.state = settings.wheelLines == n ? .on : .off
            choices.addItem(item)
            if n == 0 { choices.addItem(.separator()) }
        }
        lines.submenu = choices
        menu.addItem(lines)
        let smooth = NSMenuItem(title: L("트랙패드를 Windows식으로"), action: #selector(toggleSmooth), keyEquivalent: "")
        smooth.target = self
        smooth.state = settings.smoothStyle == .windows ? .on : .off
        menu.addItem(smooth)
    }

    @objc private func toggleWheel() { settings.wheelStyle = settings.wheelStyle == .windows ? .mac : .windows }
    @objc private func chooseLines(_ sender: NSMenuItem) { settings.wheelLines = sender.tag }
    @objc private func toggleSmooth() { settings.smoothStyle = settings.smoothStyle == .windows ? .mac : .windows }
    @objc private func openPermissions() { context.openPermissions() }

    // MARK: Epp

    public func settingsTabs() -> [EppSettingsTab] {
        [
            EppSettingsTab("general", L("일반"), keywords: [L("마우스 휠"), L("트랙패드 · 매직 마우스"), L("방향"), L("휠 한 칸에"),
                                                          L("Mac식 (자연스러운)"), L("Windows식")]) {
                ScrollGeneralTab(settings: settings)
            },
        ]
    }

    public func makeGettingStarted() -> AnyView? {
        AnyView(ScrollGettingStarted(settings: settings, openPermissions: context.openPermissions))
    }

    /// 빠른 검색 명령: "스크롤" → 스크롤 설정
    public func commands(_ query: EppSearchQuery) -> [EppSearchResult] {
        guard query.matchesCommand(L("스크롤"), L("마우스"), "scroll", "mouse", "wheel") else { return [] }
        return [
            EppSearchResult(id: "scroll.cmd.settings", title: L("스크롤 설정…"), symbol: Self.info.symbol) { [weak self] in
                self?.context.openSettings()
            },
        ]
    }

    /// epp://scroll/settings — 설정 열기
    public func handle(url: URL) {
        switch url.pathComponents.dropFirst().first ?? "settings" {
        case "settings": context.openSettings()
        default: EppLog.write("스크롤", "모르는 주소 명령 무시: \(url.path)")
        }
    }

    public static func runSelfTest() -> Bool { ScrollSelfTest.run() }
}

// MARK: - 설정

struct ScrollGeneralTab: View {
    @ObservedObject var settings: ScrollSettings
    @ObservedObject private var permissions = EppPermissions.shared

    var body: some View {
        Form {
            Section {
                Picker(L("방향"), selection: $settings.wheelStyle) {
                    ForEach(ScrollStyle.allCases) { Text($0.title).tag($0) }
                }
                Picker(L("휠 한 칸에"), selection: $settings.wheelLines) {
                    ForEach(ScrollSettings.lineChoices, id: \.self) { n in
                        Text(n == 0 ? L("macOS 그대로") : L("%ld줄", n)).tag(n)
                    }
                }
            } header: {
                Label(L("마우스 휠"), systemImage: "computermouse")
            } footer: {
                Text(L("Windows식: 휠을 아래로 굴리면 아래쪽 내용이 보여요. 줄 수를 정하면 빨리 돌려도 한 칸에 그만큼만 움직여요(Windows 기본은 3줄). macOS 그대로는 빨리 돌릴수록 더 많이 움직여요."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Picker(L("방향"), selection: $settings.smoothStyle) {
                    ForEach(ScrollStyle.allCases) { Text($0.title).tag($0) }
                }
            } header: {
                Label(L("트랙패드 · 매직 마우스"), systemImage: "rectangle.and.hand.point.up.left")
            } footer: {
                Text(L("Mac식(자연스러운): 손가락을 움직인 쪽으로 내용이 따라 움직여요. 매직 마우스처럼 매끄럽게 움직이는 마우스는 트랙패드로 쳐요."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("확인")) {
                LabeledContent(L("지금 굴린 것")) {
                    Text(settings.lastSource?.title ?? L("아직 없어요 · 마우스나 트랙패드로 굴려 보세요"))
                        .foregroundStyle(.secondary)
                }
                LabeledContent(L("macOS 자연스러운 스크롤")) {
                    Text(settings.systemNatural ? L("켬") : L("끔")).foregroundStyle(.secondary)
                }
                if !permissions.accessibility {
                    Label(L("손쉬운 사용 권한이 있어야 바뀌어요. Epp 설정 → 일반 → 권한에서 허용하세요."),
                          systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                }
                Text(L("macOS 설정과 상관없이 여기서 고른 대로 움직여요. 이 기능을 끄거나 Epp를 끝내면 macOS 설정대로 돌아가요."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// 설정 맨 위 시작하기 상자
struct ScrollGettingStarted: View {
    @ObservedObject var settings: ScrollSettings
    @ObservedObject private var permissions = EppPermissions.shared
    let openPermissions: () -> Void

    var body: some View {
        EppStepList([
            .init(L("손쉬운 사용 권한 허용하기"), done: permissions.accessibility, action: (L("권한 열기"), openPermissions)),
            .init(L("아래에서 마우스 휠과 트랙패드의 방향 고르기"), done: settings.chosen),
            .init(L("마우스나 트랙패드로 굴려서 확인하기"), done: settings.lastSource != nil),
        ], footer: L("macOS는 마우스와 트랙패드의 스크롤 방향을 한꺼번에 바꿔요. 이 기능을 켜면 따로 정할 수 있어요."))
    }
}
