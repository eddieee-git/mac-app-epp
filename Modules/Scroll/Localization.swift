import EppKit
import Foundation

enum Localization {
    static let translations = EppTranslations(pairs)
    static var english: [String: String] { translations.english }
    /// 자체 점검용: 두 번 들어간 키.
    static var duplicateKeys: [String] { translations.duplicateKeys }

    static let pairs: [(String, String)] = [
        // 이름·메뉴
        ("스크롤", "Scroll"),
        ("마우스", "Mouse"),
        ("스크롤 설정…", "Scroll Settings…"),
        ("마우스 휠을 Windows식으로", "Windows-style Mouse Wheel"),
        ("트랙패드를 Windows식으로", "Windows-style Trackpad"),
        ("손쉬운 사용 권한이 필요해요", "Accessibility Permission Needed"),
        // 방향·종류
        ("Mac식 (자연스러운)", "Mac style (natural)"),
        ("Windows식", "Windows style"),
        ("마우스 휠", "Mouse wheel"),
        ("트랙패드 · 매직 마우스", "Trackpad · Magic Mouse"),
        // 설정
        ("일반", "General"),
        ("방향", "Direction"),
        ("휠 한 칸에", "Per wheel notch"),
        ("macOS 그대로", "macOS default"),
        ("%ld줄", "%ld lines"),
        ("Windows식: 휠을 아래로 굴리면 아래쪽 내용이 보여요. 줄 수를 정하면 빨리 돌려도 한 칸에 그만큼만 움직여요(Windows 기본은 3줄). macOS 그대로는 빨리 돌릴수록 더 많이 움직여요.",
         "Windows style: rolling the wheel down shows content further down. With a line count, each notch moves exactly that much even when you spin fast (Windows uses 3). macOS default moves more the faster you spin."),
        ("Mac식(자연스러운): 손가락을 움직인 쪽으로 내용이 따라 움직여요. 매직 마우스처럼 매끄럽게 움직이는 마우스는 트랙패드로 쳐요.",
         "Mac style (natural): content follows your fingers. Smooth-scrolling mice like the Magic Mouse count as a trackpad."),
        ("확인", "Check"),
        ("지금 굴린 것", "Last scrolled with"),
        ("아직 없어요 · 마우스나 트랙패드로 굴려 보세요", "Nothing yet · scroll with your mouse or trackpad"),
        ("macOS 자연스러운 스크롤", "macOS natural scrolling"),
        ("켬", "On"),
        ("끔", "Off"),
        ("손쉬운 사용 권한이 있어야 바뀌어요. Epp 설정 → 일반 → 권한에서 허용하세요.",
         "Needs Accessibility permission. Allow it in Epp Settings → General → Permissions."),
        ("macOS 설정과 상관없이 여기서 고른 대로 움직여요. 이 기능을 끄거나 Epp를 끝내면 macOS 설정대로 돌아가요.",
         "Scrolling follows these choices whatever macOS is set to. Turn this off or quit Epp and macOS settings apply again."),
        // 시작하기
        ("손쉬운 사용 권한 허용하기", "Allow Accessibility permission"),
        ("권한 열기", "Open Permissions"),
        ("아래에서 마우스 휠과 트랙패드의 방향 고르기", "Choose directions for mouse wheel and trackpad below"),
        ("마우스나 트랙패드로 굴려서 확인하기", "Scroll with your mouse or trackpad to check"),
        ("macOS는 마우스와 트랙패드의 스크롤 방향을 한꺼번에 바꿔요. 이 기능을 켜면 따로 정할 수 있어요.",
         "macOS sets one scroll direction for both mouse and trackpad. With this on, you can set them separately."),
    ]
}

/// 화면 문구. 한국어 문구를 그대로 넘기면 Epp 언어로 돌려준다. `%@`, `%ld` 등은 args로 채운다.
func L(_ korean: String, _ args: CVarArg...) -> String {
    Localization.translations.text(korean, args)
}
