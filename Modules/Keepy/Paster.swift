import AppKit
import ApplicationServices

enum Paster {
    @MainActor
    static func write(_ item: ClipItem, store: HistoryStore, plainText: Bool, to pb: NSPasteboard = .general) {
        write([.item(item)], store: store, plainText: plainText, to: pb)
    }

    /// 여러 단계를 한 클립보드에 함께 올린다(붙여 넣지 않고 복사만 할 때). 단계 하나면 예전과 같다.
    @MainActor
    static func write(_ steps: [PasteBatch.Step], store: HistoryStore, plainText: Bool, to pb: NSPasteboard = .general) {
        let objects = steps.flatMap { objects(for: $0, store: store, plainText: plainText) }
        pb.clearContents()
        if !objects.isEmpty { pb.writeObjects(objects) }
    }

    @MainActor
    private static func objects(for step: PasteBatch.Step, store: HistoryStore, plainText: Bool) -> [NSPasteboardWriting] {
        let item: ClipItem
        switch step {
        case .text(let text):
            let entry = NSPasteboardItem()
            entry.setString(text, forType: .string)
            return [entry]
        case .item(let clip):
            item = clip
        }
        switch item.kind {
        case .text:
            let entry = NSPasteboardItem()
            entry.setString(item.text, forType: .string)
            if !plainText, let rtf = store.blobData(item.rtfFile) {
                entry.setData(rtf, forType: .rtf)
            }
            return [entry]
        case .image:
            guard let png = store.blobData(item.imageFile) else { return [] }
            let entry = NSPasteboardItem()
            entry.setData(png, forType: .png)
            if let tiff = NSImage(data: png)?.tiffRepresentation {
                entry.setData(tiff, forType: .tiff)
            }
            return [entry]
        case .file:
            if plainText {
                let entry = NSPasteboardItem()
                entry.setString(item.text, forType: .string)
                return [entry]
            }
            return item.filePaths.map { URL(fileURLWithPath: $0) as NSURL }
        }
    }

    /// ⌘V 키 입력을 보내려면 손쉬운 사용 권한이 필요하다.
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// 시스템의 권한 요청 창을 띄운다.
    static func requestTrust() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func sendPasteKeystroke() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKey: CGKeyCode = 9 // kVK_ANSI_V
        let down = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cgAnnotatedSessionEventTap)
        up?.post(tap: .cgAnnotatedSessionEventTap)
    }
}
