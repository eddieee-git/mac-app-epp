import AppKit

/// macOS 27부터 메뉴바가 창 하나로 그려져서, 구분선을 길게 늘려 왼쪽 아이콘을 밀어내던 방법이 더는 먹지 않는다
/// (구분선만 길어지고 아이콘은 그대로 — 2026-12-07 사용자 보고, 이 Mac 27.2.1에서도 같음).
/// 대신 macOS 27의 비공개 프레임워크 MenuBarClientCore가 「시험 모드」에 쓰는 허용 목록을 쓴다:
/// 메뉴바에 남길 앱(번들 ID)과 시스템 항목만 알려 주면 macOS가 나머지 아이콘을 숨기고 자리를 다시 잡는다.
/// Hidden Bar(MIT, dwarvesf/hidden `HBNativeVisibilityShim.m`)와 같은 방법이다.
///
/// 한계(macOS가 주는 대로):
/// - 앱 단위다. 아이콘이 여럿인 앱은 함께 숨거나 보인다(하나라도 「보이기」면 보인다).
/// - 시계·제어 센터·Wi-Fi 같은 시스템 항목은 늘 보인다(번호로만 남길 수 있어 모두 남긴다).
/// - 잡고 있는 동안 시계를 눌러도 알림 센터가 안 열리고, 마이크·카메라 사용 표시도 숨는다.
/// - macOS는 /Applications 안의 앱만 알아본다(27.2.1에서 잼: ~/Applications·build 폴더에서 켠 Epp는 허용해도
///   자기 아이콘까지 숨어 펼칠 버튼이 사라졌다). 그래서 /Applications 밖에서는 쓰지 않는다.
/// - 이 프로세스가 끝나면 macOS가 알아서 모두 다시 보인다(잘못돼도 Epp를 끄면 돌아온다).
@MainActor
final class NativeMenuBarVisibility {
    private static let frameworkPath = "/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore"
    /// 남길 시스템 항목 번호. 없는 번호는 무시되므로 넉넉히 준다(Hidden Bar가 27.0에서 0~63을 확인함).
    private static let systemItems = (0..<64).map { NSNumber(value: $0) }

    /// 지금 잡고 있는 허용(나중에 풀 때 쓴다).
    private var assertion: NSObject?
    private var heldBundles: [String]?
    /// 늦게 도착한 완료가 이미 푼 뒤의 것을 되살리지 않게.
    private var generation = 0

    var isHolding: Bool { assertion != nil }

    /// macOS 27 이상이고 프레임워크가 있으며 Epp가 /Applications 안에 있을 때만.
    static var isAvailable: Bool { unavailableReason == nil }

    static var unavailableReason: String? {
        guard ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0)) else {
            return "macOS 27 미만"
        }
        guard Bundle.main.bundleURL.resolvingSymlinksInPath().path.hasPrefix("/Applications/") else { return "/Applications 밖에서 켬" }
        guard dlopen(frameworkPath, RTLD_NOW | RTLD_LOCAL) != nil,
              let configuration = NSClassFromString("MBAssessmentModeConfiguration"),
              let assertion = NSClassFromString("MBAssessmentModeAssertion"),
              class_respondsToSelector(configuration, initSelector),
              class_respondsToSelector(assertion, activateSelector),
              class_respondsToSelector(assertion, NSSelectorFromString("invalidate")) else { return "MenuBarClientCore 없음" }
        return nil
    }

    private static let initSelector = NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")
    private static let activateSelector = NSSelectorFromString("activateWithConfiguration:completionHandler:")

    /// `bundles`(와 시스템 항목)만 남기고 숨긴다. 이미 같은 목록이면 그대로 둔다.
    func hold(allowing bundles: [String], completion: @escaping (Bool) -> Void = { _ in }) {
        let bundles = Array(Set(bundles)).sorted()
        if isHolding, heldBundles == bundles { completion(true); return }
        guard Self.isAvailable,
              let configurationClass = NSClassFromString("MBAssessmentModeConfiguration") as? NSObject.Type,
              let assertionClass = NSClassFromString("MBAssessmentModeAssertion") as? NSObject.Type else {
            completion(false); return
        }
        typealias InitFn = @convention(c) (AnyObject, Selector, NSArray, NSArray) -> AnyObject?
        typealias ActivateFn = @convention(c) (AnyObject, Selector, AnyObject, @escaping @convention(block) (NSError?) -> Void) -> Void
        guard let initIMP = class_getMethodImplementation(configurationClass, Self.initSelector),
              let activateIMP = class_getMethodImplementation(assertionClass, Self.activateSelector),
              let blank = configurationClass.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue(),
              let configuration = unsafeBitCast(initIMP, to: InitFn.self)(blank, Self.initSelector,
                                                                          Self.systemItems as NSArray, bundles as NSArray) else {
            completion(false); return
        }
        generation += 1
        let mine = generation
        let next = assertionClass.init()
        unsafeBitCast(activateIMP, to: ActivateFn.self)(next, Self.activateSelector, configuration) { [weak self] error in
            DispatchQueue.main.async {
                guard let self else { return }
                guard error == nil, mine == self.generation else {
                    if let error { ItemStore.log("native hide: failed \(error.localizedDescription)") }
                    if error == nil { next.perform(NSSelectorFromString("invalidate")) }   // 그사이 풀었거나 새로 잡음
                    completion(false)
                    return
                }
                // 새 허용이 자리 잡은 뒤에 예전 것을 푼다(사이에 아이콘이 깜빡이지 않게).
                self.assertion?.perform(NSSelectorFromString("invalidate"))
                self.assertion = next
                self.heldBundles = bundles
                ItemStore.log("native hide: holding, \(bundles.count) apps allowed")
                completion(true)
            }
        }
    }

    /// 모두 다시 보인다.
    func release() {
        generation += 1
        assertion?.perform(NSSelectorFromString("invalidate"))
        assertion = nil
        heldBundles = nil
    }
}
