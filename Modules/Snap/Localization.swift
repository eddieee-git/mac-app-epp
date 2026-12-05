import EppKit
import Foundation

enum Localization {
    static let translations = EppTranslations(pairs)
    static var english: [String: String] { translations.english }
    /// 자체 점검용: 두 번 들어간 키.
    static var duplicateKeys: [String] { translations.duplicateKeys }

    static let pairs: [(String, String)] = [
        // 동작
        ("왼쪽 반", "Left Half"),
        ("오른쪽 반", "Right Half"),
        ("왼쪽 ⅓", "Left Third"),
        ("가운데 ⅓", "Center Third"),
        ("오른쪽 ⅓", "Right Third"),
        ("다음 화면으로", "Next Display"),
        ("이전 화면으로", "Previous Display"),
        // 알림
        ("창을 옮기려면 손쉬운 사용 권한이 필요해요", "Moving windows needs Accessibility permission"),
        ("권한 열기", "Open Permissions"),
        ("옮길 창이 없어요", "No window to move"),
        ("이 창은 옮길 수 없어요", "This window can't be moved"),
        ("연결된 화면이 하나예요", "Only one display is connected"),
        // 검색
        ("창 정리", "Window Snap"),
        ("창", "Window"),
        // 설정
        ("일반", "General"),
        ("단축키", "Shortcuts"),
        ("전역 단축키", "Global shortcuts"),
        ("왼쪽 · 오른쪽 반", "Left · right half"),
        ("반을 다시 누르면 ⅓ · ⅔로", "Press half again for ⅓ · ⅔"),
        ("왼쪽 반을 한 번 더 누르면 왼쪽 ⅓, 또 누르면 ⅔, 또 누르면 다시 반이 돼요. 오른쪽도 같아요.",
         "Press Left Half again for the left third, again for two thirds, and again to go back to half. Same for the right."),
        ("다른 화면으로", "Other displays"),
        ("모니터가 여럿이면 창을 왼쪽·오른쪽 화면으로 넘겨요. 넘어간 화면에서도 같은 비율의 자리와 크기를 지켜요(반은 반으로, ⅓은 ⅓로). 끝 화면에서 더 가면 반대쪽 끝 화면으로 가요.",
         "With several displays, moves the window to the display on the left or right, keeping the same relative place and size (a half stays a half, a third stays a third). Past the last display it wraps to the other end."),
        ("손쉬운 사용 권한이 있어야 창을 옮겨요. Epp 설정 → 일반 → 권한에서 허용하세요.",
         "Needs Accessibility permission to move windows. Allow it in Epp Settings → General → Permissions."),
        ("앞에 있는 앱의 창을 옮겨요. Epp 메뉴의 창 정리 ▸에서 골라도 돼요. 창 크기를 바꿀 수 없는 앱은 자리만 옮겨요.",
         "Moves the front app's window. You can also pick from Window Snap ▸ in the Epp menu. Windows that can't be resized are only moved."),
        ("%@에서 이미 써요", "Already used by %@"),
        // 시작하기
        ("손쉬운 사용 권한 허용하기", "Allow Accessibility permission"),
        ("아무 창에서 ⌥⌘← 나 ⌥⌘→ 눌러 보기", "Press ⌥⌘← or ⌥⌘→ in any window"),
        ("⌥⌘← →를 계속 누르면 ½ → ⅓ → ⅔로 바뀌어요. ⌃⌥⌘← →는 다른 모니터로 넘기고, ⌃⌥D · F · G는 왼쪽 · 가운데 · 오른쪽 ⅓이에요. 단축키 탭에서 모두 바꿀 수 있어요.",
         "Keep pressing ⌥⌘← → to go ½ → ⅓ → ⅔. ⌃⌥⌘← → moves to another display, and ⌃⌥D · F · G are the left · center · right thirds. Change any of them in the Shortcuts tab."),
    ]
}

/// 화면 문구. 한국어 문구를 그대로 넘기면 Epp 언어로 돌려준다. `%@`, `%ld` 등은 args로 채운다.
func L(_ korean: String, _ args: CVarArg...) -> String {
    Localization.translations.text(korean, args)
}
