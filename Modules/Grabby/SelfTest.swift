import AppKit
import EppKit
import Carbon
import CryptoKit

// 자동 점검. Xcode 없이(Command Line Tools만으로) 돌릴 수 있게 앱 안에 둔다.
// 실행: ./scripts/test.sh  (또는 swift run Grabby --self-test)
// 실제 보관함과 설정은 건드리지 않는다(보관함은 임시 폴더를 쓴다).

@MainActor
enum SelfTest {
    private static var failures: [String] = []
    private static var count = 0
    private static var current = ""

    static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String = "", line: Int = #line) {
        count += 1
        let ok = (try? condition()) ?? false
        if !ok { failures.append("\(current) (줄 \(line)) \(message)") }
    }

    static func run() -> Int32 {
        failures = []
        count = 0
        EventLog.isEnabled = false
        defer { EventLog.isEnabled = true }
        // 점검은 키체인을 쓰지 않고 시험용 열쇠로 암호화한다.
        let realCrypto = CaptureFiles.crypto
        CaptureFiles.crypto = EppCrypto(testKey: SymmetricKey(size: .bits256))
        defer { CaptureFiles.crypto = realCrypto }
        // 설정을 쓰는 점검은 늘 임시 저장소로 한다. 예전에는 `shared == nil`일 때만 바꿨는데 shared는 nil이 될 수 없어서
        // 점검이 앱 기본 저장소(~/Library/Preferences/Epp.plist)에 단축키 설정을 써 두었다.
        // shared를 처음 읽을 때 GrabbyStorage.defaults로 만들어지며 단축키를 써 두므로, 읽기 전에 저장소부터 바꾼다.
        let suite = UserDefaults.testSuiteName("grabby-selftest")
        let testDefaults = UserDefaults(suiteName: suite)!
        let realDefaults = GrabbyStorage.defaults
        GrabbyStorage.defaults = testDefaults
        let realSettings = AppSettings.shared
        AppSettings.shared = AppSettings(defaults: testDefaults)
        defer {
            AppSettings.shared = realSettings
            GrabbyStorage.defaults = realDefaults
            UserDefaults.removeTestSuite(suite)
        }
        let suites: [(String, () throws -> Void)] = [
            ("AnnotationTests.codableRoundTrip", SelfTest_AnnotationTests.test_codableRoundTrip),
            ("AnnotationTests.paletteColorStaysSystemColor", SelfTest_AnnotationTests.test_paletteColorStaysSystemColor),
            ("AnnotationTests.unknownKindFailsInsteadOfCrashing", SelfTest_AnnotationTests.test_unknownKindFailsInsteadOfCrashing),
            ("AnnotationTests.offsetMovesEveryPoint", SelfTest_AnnotationTests.test_offsetMovesEveryPoint),
            ("AnnotationTests.colorAndWidthChanges", SelfTest_AnnotationTests.test_colorAndWidthChanges),
            ("AnnotationTests.paletteEntries", SelfTest_AnnotationTests.test_paletteEntries),
            ("CanvasTests.handlesReshape", SelfTest_CanvasTests.test_handlesReshape),
            ("CanvasTests.deleteUndoRedo", SelfTest_CanvasTests.test_deleteUndoRedo),
            ("CanvasTests.recolorSelectedIsUndoable", SelfTest_CanvasTests.test_recolorSelectedIsUndoable),
            ("CanvasTests.cropKeepsMarksInPlace", SelfTest_CanvasTests.test_cropKeepsMarksInPlace),
            ("CanvasTests.renderKeepsResolution", SelfTest_CanvasTests.test_renderKeepsResolution),
            ("CanvasTests.markerStroke", SelfTest_CanvasTests.test_markerStroke),
            ("CanvasTests.selectedImageUsesSelection", SelfTest_CanvasTests.test_selectedImageUsesSelection),
            ("CanvasTests.beautifyAddsPadding", SelfTest_CanvasTests.test_beautifyAddsPadding),
            ("KeyTests.latinLetters", SelfTest_KeyTests.test_latinLetters),
            ("KeyTests.koreanInputMapsToKeyLetter", SelfTest_KeyTests.test_koreanInputMapsToKeyLetter),
            ("KeyTests.questionMarkAndSlash", SelfTest_KeyTests.test_questionMarkAndSlash),
            ("KeyTests.fallsBackToKeyPosition", SelfTest_KeyTests.test_fallsBackToKeyPosition),
            ("KeyTests.everyToolHasAShortcut", SelfTest_KeyTests.test_everyToolHasAShortcut),
            ("KeyTests.systemScreenshotShortcutsAreRejected", SelfTest_KeyTests.test_systemScreenshotShortcutsAreRejected),
            ("KeyTests.defaultShortcutsDoNotCollide", SelfTest_KeyTests.test_defaultShortcutsDoNotCollide),
            ("KeyTests.displayText", SelfTest_KeyTests.test_displayText),
            ("KeyTests.loupeSizeAndCorner", SelfTest_KeyTests.test_loupeSizeAndCorner),
            ("KeyTests.stitchesScreens", SelfTest_KeyTests.test_stitchesScreens),
            ("ScrollTests.stitchesScrolledFrames", SelfTest_ScrollTests.test_stitchesScrolledFrames),
            ("KeyTests.clipboardKeepsSizeAndScale", SelfTest_KeyTests.test_clipboardKeepsSizeAndScale),
            ("StoreTests.pruneOldKeepsRecentAndKept", SelfTest_StoreTests.test_pruneOldKeepsRecentAndKept),
            ("KeyTests.codeLinksOpenOnlyWebAddresses", SelfTest_KeyTests.test_codeLinksOpenOnlyWebAddresses),
            ("KeyTests.readsQRCode", SelfTest_KeyTests.test_readsQRCode),
            ("StoreTests.pruneKeepsNewestAndKept", SelfTest_StoreTests.test_pruneKeepsNewestAndKept),
            ("StoreTests.removeAllKeepsKeptWhenAsked", SelfTest_StoreTests.test_removeAllKeepsKeptWhenAsked),
            ("StoreTests.removeAllExceptOne", SelfTest_StoreTests.test_removeAllExceptOne),
            ("Capture.timeoutStopsWaiting", SelfTest.test_captureTimeout),
            ("StoreTests.tabLookIgnoresRecognizedText", SelfTest.test_tabLookIgnoresText),
            ("StoreTests.editableKeepsOriginalAndMarks", SelfTest_StoreTests.test_editableKeepsOriginalAndMarks),
            ("StoreTests.reloadsFromDisk", SelfTest_StoreTests.test_reloadsFromDisk),
            ("StoreTests.oldIndexWithoutNewFieldsStillLoads", SelfTest_StoreTests.test_oldIndexWithoutNewFieldsStillLoads),
            ("StoreTests.searchMatchesNoteAndText", SelfTest_StoreTests.test_searchMatchesNoteAndText),
        ]
        for (name, test) in suites {
            current = name
            do { try test() } catch { failures.append("\(name): \(error)") }
        }
        print("점검 \(suites.count)개 묶음, 확인 \(count)개")
        if failures.isEmpty {
            print("✓ 모두 통과")
            return 0
        }
        for failure in failures { print("✘ \(failure)") }
        return 1
    }

    struct Missing: Error {}
}

@MainActor
enum SelfTest_AnnotationTests {
    static func expect(_ c: @autoclosure () throws -> Bool, _ m: String = "", line: Int = #line) { SelfTest.expect(try c(), m, line: line) }
    static func require<T>(_ v: T?) throws -> T { guard let v else { throw SelfTest.Missing() }; return v }

    static let all: [Annotation] = [
        .arrow(from: CGPoint(x: 1, y: 2), to: CGPoint(x: 30, y: 40), color: .systemRed, width: 4),
        .line(from: .zero, to: CGPoint(x: 10, y: 0), color: .systemBlue, width: 2),
        .rect(CGRect(x: 5, y: 5, width: 20, height: 10), color: .systemGreen, width: 8),
        .ellipse(CGRect(x: 0, y: 0, width: 50, height: 30), color: .black, width: 4),
        .pen([CGPoint(x: 0, y: 0), CGPoint(x: 3, y: 4), CGPoint(x: 9, y: 1)], color: .white, width: 2),
        .text("안녕 Grabby", origin: CGPoint(x: 12, y: 8), color: .systemYellow, size: 32),
        .step(center: CGPoint(x: 20, y: 20), number: 3, color: .systemRed, level: 2),
        .highlight(CGRect(x: 1, y: 1, width: 5, height: 5), color: .systemYellow),
        .marker([CGPoint(x: 4, y: 4), CGPoint(x: 20, y: 6), CGPoint(x: 40, y: 5)], color: .systemYellow, width: 18),
        .mosaic(CGRect(x: 2, y: 2, width: 8, height: 8)),
        .blur(CGRect(x: 3, y: 3, width: 9, height: 9)),
        .arrow(from: .zero, to: CGPoint(x: 5, y: 5), color: NSColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1), width: 4),
    ]

    private static func json(_ value: [Annotation]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(value)
    }

    static func test_codableRoundTrip() throws {
        let data = try json(SelfTest_AnnotationTests.all)
        let decoded = try JSONDecoder().decode([Annotation].self, from: data)
        expect(decoded.count == SelfTest_AnnotationTests.all.count)
        expect(try json(decoded) == data)
    }

    static func test_paletteColorStaysSystemColor() throws {
        let data = try json([.rect(.zero, color: .systemRed, width: 4)])
        let decoded = try JSONDecoder().decode([Annotation].self, from: data)
        // 팔레트 색은 번호로 저장해서 다크 모드에 맞춰 바뀌는 시스템 색 그대로 돌아와야 한다.
        expect(decoded.first?.color == .systemRed)
    }

    static func test_unknownKindFailsInsteadOfCrashing() {
        let bad = Data(#"[{"kind":"triangle"}]"#.utf8)
        expect((try? JSONDecoder().decode([Annotation].self, from: bad)) == nil)
    }

    static func test_offsetMovesEveryPoint() throws {
        let moved = SelfTest_AnnotationTests.all.map { $0.offsetBy(dx: 10, dy: -5) }
        for (before, after) in zip(SelfTest_AnnotationTests.all, moved) {
            let a = AnnotationCanvas.bounds(of: before), b = AnnotationCanvas.bounds(of: after)
            expect(abs(b.minX - a.minX - 10) < 0.001)
            expect(abs(b.minY - a.minY + 5) < 0.001)
        }
    }

    static func test_paletteEntries() {
        // 사용자 팔레트 색은 "#RRGGBB"로 저장하고 그대로 돌아와야 한다(Cloudflare 주황 #F38020).
        let orange = AppSettings.color(from: "#F38020")
        expect(orange != nil)
        expect(AppSettings.hex(orange!) == "#F38020")
        expect(AppSettings.color(from: "system:0") == .systemRed)
        expect(AppSettings.color(from: "system:99") == nil)
        expect(AppSettings.color(from: "#ZZZZZZ") == nil)
        expect(AppSettings.defaultPalette.count == AnnotationCanvas.systemColors.count)
    }

    static func test_colorAndWidthChanges() {
        let arrow = Annotation.arrow(from: .zero, to: CGPoint(x: 5, y: 5), color: .systemRed, width: 4)
        expect(arrow.withColor(.systemBlue).color == .systemBlue)
        expect(arrow.withWidthLevel(2).widthLevel == 2)
        let text = Annotation.text("a", origin: .zero, color: .black, size: 20)
        expect(text.withWidthLevel(0).widthLevel == 0)
        // 모자이크는 색이 없고 바뀌지 않는다.
        expect(Annotation.mosaic(.zero).withColor(.systemRed).color == nil)
    }
}

@MainActor
enum SelfTest_CanvasTests {
    static func expect(_ c: @autoclosure () throws -> Bool, _ m: String = "", line: Int = #line) { SelfTest.expect(try c(), m, line: line) }
    static func require<T>(_ v: T?) throws -> T { guard let v else { throw SelfTest.Missing() }; return v }

    private static func image(width: Int, height: Int) -> CGImage {
        ScreenShot.white(width: width, height: height)!
    }

    private static func canvas(_ annotations: [Annotation] = []) -> AnnotationCanvas {
        let canvas = AnnotationCanvas(image: image(width: 200, height: 100), pixelScale: 2)
        canvas.load(image(width: 200, height: 100), pixelScale: 2, annotations: annotations)
        return canvas
    }

    static func test_deleteUndoRedo() {
        let c = canvas(Array(SelfTest_AnnotationTests.all.prefix(2)))
        c.selectedIndex = 0
        expect(c.deleteSelected())
        expect(c.annotations.count == 1)
        expect(c.isDirty)
        c.undo()
        expect(c.annotations.count == 2)
        c.redo()
        expect(c.annotations.count == 1)
        // 고른 게 없으면 지우지 않는다.
        expect(!c.deleteSelected())
    }

    /// 손잡이로 크기·모양 바꾸기: 네모는 맞은편이 남고, 거꾸로 끌어도 뒤집힌 네모가 되며, 선은 끝점만 옮긴다.
    static func test_handlesReshape() {
        let box = Annotation.rect(CGRect(x: 10, y: 10, width: 40, height: 20), color: .systemRed, width: 4)
        expect(box.handles.count == 8)
        expect(box.reshaped(.box(x: 1, y: 1), to: CGPoint(x: 70, y: 50)).frameRect == CGRect(x: 10, y: 10, width: 60, height: 40))
        expect(box.reshaped(.box(x: 0.5, y: 0), to: CGPoint(x: 99, y: 0)).frameRect == CGRect(x: 10, y: 0, width: 40, height: 30))
        expect(box.reshaped(.box(x: 0, y: 0), to: CGPoint(x: 60, y: 40)).frameRect == CGRect(x: 50, y: 30, width: 10, height: 10))
        expect(box.reshaped(.box(x: 1, y: 1), to: .zero).color == .systemRed)
        let line = Annotation.line(from: .zero, to: CGPoint(x: 10, y: 0), color: .systemBlue, width: 2)
        expect(line.handles.map(\.0) == [.start, .end])
        if case let .line(a, b, _, _) = line.reshaped(.end, to: CGPoint(x: 5, y: 5)) {
            expect(a == .zero && b == CGPoint(x: 5, y: 5))
        } else { expect(false, "line stays a line") }
        expect(Annotation.step(center: .zero, number: 1, color: .red, level: 0).handles.isEmpty)
        expect(Annotation.mosaic(CGRect(x: 0, y: 0, width: 5, height: 5)).handles.count == 8)
    }

    static func test_recolorSelectedIsUndoable() {
        let c = canvas([.rect(CGRect(x: 0, y: 0, width: 10, height: 10), color: .systemRed, width: 4)])
        c.selectedIndex = 0
        c.applyColor(3)
        expect(c.annotations.first?.color == AnnotationCanvas.palette[3])
        c.undo()
        expect(c.annotations.first?.color == .systemRed)
    }

    static func test_cropKeepsMarksInPlace() {
        let c = canvas([.rect(CGRect(x: 30, y: 20, width: 10, height: 10), color: .systemRed, width: 4)])
        c.selectionRect = CGRect(x: 20, y: 10, width: 40, height: 30)
        expect(c.cropToSelection())
        // 포인트 40×30, 배율 2 → 픽셀 80×60
        expect(c.image.width == 80 && c.image.height == 60)
        expect(AnnotationCanvas.bounds(of: c.annotations[0]).minX == 10 - 2)
        expect(c.selectionRect == nil)
    }

    static func test_renderKeepsResolution() {
        let c = canvas([.arrow(from: .zero, to: CGPoint(x: 50, y: 30), color: .systemRed, width: 4)])
        let out = c.render()
        expect(out.width == 200 && out.height == 100)
    }

    /// 형광펜 긋기: 색·굵기가 바뀌고, ⇧는 곧게, 결과 이미지에 비치게 칠해지며 한 획 안에서 겹쳐도 진해지지 않는다.
    static func test_markerStroke() throws {
        let mark = Annotation.marker([CGPoint(x: 10, y: 25), CGPoint(x: 90, y: 25)], color: .black, width: 18)
        expect(mark.handles.isEmpty)
        expect(mark.widthLevel == 1 && mark.withWidthLevel(2).widthLevel == 2)
        expect(mark.withColor(.systemBlue).color == .systemBlue)
        expect(AnnotationCanvas.bounds(of: mark) == CGRect(x: 1, y: 16, width: 98, height: 18))
        let start = [CGPoint(x: 10, y: 10), CGPoint(x: 12, y: 14)]
        expect(AnnotationCanvas.markerPoints(start, adding: CGPoint(x: 60, y: 15), straight: false).count == 3)
        let straight = AnnotationCanvas.markerPoints(start, adding: CGPoint(x: 60, y: 15), straight: true)
        expect(straight.count == 2 && abs(straight[1].y - 10) < 0.001, "⇧면 가로로 곧게")
        func gray(_ points: [CGPoint], x: Int, y: Int) throws -> CGFloat {
            let out = NSBitmapImageRep(cgImage: canvas([.marker(points, color: .black, width: 18)]).render())
            return try require(out.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)).redComponent
        }
        let once = try gray([CGPoint(x: 10, y: 25), CGPoint(x: 90, y: 25)], x: 100, y: 50)
        let back = try gray([CGPoint(x: 10, y: 25), CGPoint(x: 90, y: 25), CGPoint(x: 10, y: 25)], x: 100, y: 50)
        expect(once > 0.5 && once < 0.8, "비치게 칠함 \(once)")
        expect(abs(once - back) < 0.02, "되돌아 그어도 같은 진하기 \(once) \(back)")
        expect(try gray([CGPoint(x: 10, y: 25), CGPoint(x: 90, y: 25)], x: 100, y: 90) > 0.99, "밖은 그대로")
    }

    static func test_selectedImageUsesSelection() {
        let c = canvas()
        c.selectionRect = CGRect(x: 10, y: 10, width: 25, height: 15)
        expect(c.selectedImage()?.width == 50)
        expect(c.selectedImage()?.height == 30)
    }

    static func test_beautifyAddsPadding() {
        let source = image(width: 100, height: 60)
        let out = Beautifier.apply(source, scale: 1)
        let pad = Beautifier.paddings[AppSettings.shared.beautifyPadding]
        expect(out.width == 100 + Int(pad * 2))
        expect(out.height == 60 + Int(pad * 2))
    }
}

@MainActor
enum SelfTest_KeyTests {
    static func expect(_ c: @autoclosure () throws -> Bool, _ m: String = "", line: Int = #line) { SelfTest.expect(try c(), m, line: line) }
    static func require<T>(_ v: T?) throws -> T { guard let v else { throw SelfTest.Missing() }; return v }

    /// 확대경: 20pt쯤을 8배로(가운데 픽셀이 있게 홀수), 자리는 오른쪽 아래, 마우스가 가까우면 다른 구석.
    static func test_loupeSizeAndCorner() {
        let retina = LoupeView(scale: 2), plain = LoupeView(scale: 1)
        expect(retina.pixels == 41 && retina.cell == 4, "레티나 \(retina.pixels)px × \(retina.cell)pt")
        expect(plain.pixels == 21 && plain.cell == 8, "일반 \(plain.pixels)px × \(plain.cell)pt")
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900), size = retina.frame.size, m = LoupeView.margin
        let bottomRight = CGPoint(x: 1440 - m - size.width, y: 900 - m - size.height)
        let bottomLeft = CGPoint(x: m, y: 900 - m - size.height)
        expect(LoupeView.origin(size: size, in: screen, avoiding: CGPoint(x: 400, y: 300), current: .zero) == bottomRight)
        expect(LoupeView.origin(size: size, in: screen, avoiding: CGPoint(x: 1400, y: 860), current: bottomRight) == bottomLeft, "마우스가 오른쪽 아래면 왼쪽 아래로")
        expect(LoupeView.origin(size: size, in: screen, avoiding: CGPoint(x: 400, y: 300), current: bottomLeft) == bottomLeft, "괜찮으면 그 자리에 둔다")
        let top = LoupeView.origin(size: size, in: screen, avoiding: CGPoint(x: 700, y: 450), current: .zero,
                                   keepingClear: [CGRect(x: 0, y: 500, width: 1440, height: 400)])
        expect(top.y == m, "아래를 다 가리면 위 구석으로")
    }

    static func test_codeLinksOpenOnlyWebAddresses() {
        expect(CodeReader.webURL("https://example.com/a?b=1") != nil)
        expect(CodeReader.webURL("http://example.com") != nil)
        expect(CodeReader.webURL("HTTPS://EXAMPLE.COM") != nil)
        expect(CodeReader.webURL("file:///etc/passwd") == nil, "파일 주소는 열지 않음")
        expect(CodeReader.webURL("javascript:alert(1)") == nil)
        expect(CodeReader.webURL("smb://server/share") == nil)
        expect(CodeReader.webURL("WIFI:S:home;T:WPA;P:secret;;") == nil)
        expect(CodeReader.webURL("https://") == nil)
        expect(CodeReader.webURL("hello world") == nil)
    }

    /// CoreImage로 만든 QR을 다시 읽어 본다.
    static func test_readsQRCode() throws {
        let filter = CIFilter(name: "CIQRCodeGenerator")!
        filter.setValue(Data("https://github.com/eddieee-git/mac-app-grabby".utf8), forKey: "inputMessage")
        let output = try require(filter.outputImage).transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        // 둘레에 여백을 둬야 잘 읽힌다.
        let padded = output.transformed(by: CGAffineTransform(translationX: 40, y: 40))
            .composited(over: CIImage(color: .white).cropped(to: output.extent.insetBy(dx: -40, dy: -40).offsetBy(dx: 40, dy: 40)))
        let image = try require(CIContext().createCGImage(padded, from: padded.extent))
        let semaphore = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var values: [String] = []
        Task.detached {
            values = await CodeReader.read(image)
            semaphore.signal()
        }
        semaphore.wait()
        expect(values == ["https://github.com/eddieee-git/mac-app-grabby"], "읽은 값: \(values)")
    }

    private static func solid(_ width: Int, _ height: Int) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
        context.setFillColor(NSColor.systemRed.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    static func test_stitchesScreens() {
        // 왼쪽 1x 화면(100x50)과 그 오른쪽 위로 걸친 2x 화면(80x60): 합친 영역 180x70, 배율 2
        let whole = stitchScreens([(solid(100, 50), CGRect(x: 0, y: 0, width: 100, height: 50), 1),
                                   (solid(160, 120), CGRect(x: 100, y: 10, width: 80, height: 60), 2)])
        expect(whole?.frame == CGRect(x: 0, y: 0, width: 180, height: 70))
        expect(whole?.scale == 2)
        expect(whole?.image.width == 360 && whole?.image.height == 140)
        let single = stitchScreens([(solid(10, 10), CGRect(x: 5, y: 5, width: 10, height: 10), 1)])
        expect(single?.frame.origin == CGPoint(x: 5, y: 5))
    }

    static func test_clipboardKeepsSizeAndScale() {
        let board = NSPasteboard(name: NSPasteboard.Name("com.eddieee.Grabby.selftest"))
        defer { board.releaseGlobally() }
        Clipboard.copy(solid(40, 20), scale: 2, to: board)
        let back = Clipboard.image(from: board)
        expect(back?.image.width == 40 && back?.image.height == 20)
        expect(back?.scale == 2)
        expect(board.data(forType: .png) != nil)
    }

    private static func key(_ chars: String, code: Int, flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                         characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: UInt16(code))!
    }

    static func test_latinLetters() {
        expect(KeyLetter.of(key("t", code: kVK_ANSI_T, flags: .command)) == "t")
        expect(KeyLetter.of(key("R", code: kVK_ANSI_R)) == "r")
    }

    static func test_koreanInputMapsToKeyLetter() {
        // 한글 입력 상태에서 R 자리를 누르면 'ㄱ'이 들어온다.
        expect(KeyLetter.of(key("ㄱ", code: kVK_ANSI_R)) == "r")
        expect(KeyLetter.of(key("ㅅ", code: kVK_ANSI_T, flags: .command)) == "t")
        expect(Tool.forLetter(KeyLetter.of(key("ㅍ", code: kVK_ANSI_V))) == .select)
    }

    static func test_questionMarkAndSlash() {
        expect(KeyLetter.of(key("?", code: kVK_ANSI_Slash, flags: .shift)) == "/")
        expect(KeyLetter.of(key("/", code: kVK_ANSI_Slash)) == "/")
    }

    static func test_fallsBackToKeyPosition() {
        expect(KeyLetter.of(key("", code: kVK_ANSI_C)) == "c")
    }

    static func test_everyToolHasAShortcut() {
        for tool in Tool.allCases {
            let letters: [Tool: Character] = [.select: "v", .arrow: "a", .line: "l", .rect: "r", .ellipse: "o", .pen: "p",
                                              .text: "t", .step: "n", .highlight: "h", .marker: "g", .mosaic: "m", .blur: "b"]
            expect(Tool.forLetter(letters[tool]) == tool)
            expect(Tool(key: tool.key) == tool)
            expect(NSImage(systemSymbolName: tool.symbol, accessibilityDescription: nil) != nil, "아이콘 \(tool.symbol)")
        }
    }

    static func test_systemScreenshotShortcutsAreRejected() {
        let shiftCommand = UInt32(shiftKey | cmdKey)
        expect(HotKeyConflicts.systemShortcut(KeyCombo(keyCode: UInt32(kVK_ANSI_4), modifiers: shiftCommand, key: "4")) == "⇧⌘4")
        expect(HotKeyConflicts.systemShortcut(KeyCombo.defaults[HotKeyAction.captureArea.rawValue]!) == nil)
        // 기본값 ⇧⌘3·⇧⌘4는 macOS 단축키와 같다는 걸 알아채야 한다(끄도록 안내하려고).
        expect(HotKeyConflicts.systemShortcut(KeyCombo.defaults[HotKeyAction.captureFullScreen.rawValue]!) == "⇧⌘3")
        expect(HotKeyConflicts.systemShortcut(KeyCombo.defaults[HotKeyAction.captureWindow.rawValue]!) == "⇧⌘4")
    }

    static func test_defaultShortcutsDoNotCollide() {
        let combos = Array(KeyCombo.defaults.values)
        expect(Set(combos.map { "\($0.keyCode)-\($0.modifiers)" }).count == combos.count)
        expect(KeyCombo.defaults.count == HotKeyAction.allCases.count)
    }

    static func test_displayText() {
        let combo = KeyCombo(keyCode: UInt32(kVK_ANSI_Grave), modifiers: UInt32(controlKey | cmdKey), key: "`")
        expect(combo.displayText == "⌃⌘₩")
    }
}

@MainActor
enum SelfTest_StoreTests {
    static func expect(_ c: @autoclosure () throws -> Bool, _ m: String = "", line: Int = #line) { SelfTest.expect(try c(), m, line: line) }
    static func require<T>(_ v: T?) throws -> T { guard let v else { throw SelfTest.Missing() }; return v }

    private static func tempStore() -> (CaptureStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GrabbyTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (CaptureStore(directory: dir), dir)
    }

    private static var image: CGImage { ScreenShot.white(width: 20, height: 10)! }

    static func test_pruneOldKeepsRecentAndKept() {
        let (store, dir) = tempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        for _ in 0..<3 { store.add(image, scale: 1) }
        store.setKept(store.items.last!, true)
        expect(store.pruneOld(days: 0, now: Date().addingTimeInterval(100 * 86_400)) == 0)   // 끈 상태
        expect(store.pruneOld(days: 7, now: Date()) == 0)                                    // 아직 7일 안 됨
        let removed = store.pruneOld(days: 7, now: Date().addingTimeInterval(8 * 86_400))
        store.flush()
        expect(removed == 2)
        expect(store.items.count == 1 && store.items[0].isKept)
    }

    static func test_pruneKeepsNewestAndKept() {
        let (store, dir) = tempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        for _ in 0..<5 { store.add(image, scale: 1) }
        let oldest = store.items.last!
        store.setKept(oldest, true)
        let removed = store.prune(limit: 2)
        store.flush()
        expect(removed == 2)
        // 고정한 가장 오래된 것 + 최신 2개
        expect(store.items.count == 3)
        expect(store.items.contains { $0.id == oldest.id })
        // 남은 캡처의 파일은 있고, 정리된 캡처의 파일은 지워져야 한다.
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".png") }) ?? []
        expect(files.count == 3, "png \(files.count)개")
        // 보관함 파일은 암호화돼 있고, 다시 열면 읽힌다. 내보낸 사본은 평문 PNG다.
        let raw = (try? Data(contentsOf: dir.appendingPathComponent(files[0]))) ?? Data()
        expect(EppCrypto.isEncrypted(raw), "캡처 파일은 암호화")
        expect(CaptureStore(directory: dir).items.count == 3, "암호화한 목록을 다시 읽음")
        let exported = store.exportURL(for: store.items[0])
        let plain = exported.flatMap { try? Data(contentsOf: $0) } ?? Data()
        expect(plain.starts(with: Data([0x89, 0x50, 0x4E, 0x47])), "끌어다 놓을 사본은 평문 PNG")
        CaptureFiles.cleanExports()
    }

    static func test_removeAllKeepsKeptWhenAsked() {
        let (store, dir) = tempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        for _ in 0..<3 { store.add(image, scale: 1) }
        store.setKept(store.items[1], true)
        expect(store.removeAll(keepKept: true) == 2)
        expect(store.items.count == 1)
        expect(store.removeAll(keepKept: false) == 1)
        expect(store.items.isEmpty)
    }

    static func test_removeAllExceptOne() {
        let (store, dir) = tempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        for _ in 0..<4 { store.add(image, scale: 1) }
        let keep = store.items[2]
        store.setKept(store.items[0], true)
        expect(store.removeAll(keepKept: true, except: keep.id) == 2)
        expect(Set(store.items.map(\.id)) == Set([keep.id, store.items.first { $0.isKept }!.id]))
        expect(store.removeAll(keepKept: false, except: keep.id) == 1)
        expect(store.items.map(\.id) == [keep.id])
    }

    static func test_editableKeepsOriginalAndMarks() throws {
        let (store, dir) = tempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let marks: [Annotation] = [.rect(CGRect(x: 1, y: 1, width: 5, height: 5), color: .systemRed, width: 2)]
        let (item, _) = store.add(image, scale: 1, original: image, annotations: marks)
        let editable = try require(store.editable(for: item))
        expect(editable.annotations.count == 1)
        // 표시 없이 다시 저장하면 원본·표시 파일을 지운다.
        store.replace(item, with: image)
        expect(store.editable(for: item)?.annotations.isEmpty == true)
    }

    static func test_reloadsFromDisk() {
        let (store, dir) = tempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (item, _) = store.add(image, scale: 2)
        store.setNote(item, "  회의 자료  ")
        store.flush()
        let reopened = CaptureStore(directory: dir)
        expect(reopened.items.count == 1)
        expect(reopened.items[0].note == "회의 자료")
        expect(reopened.items[0].scale == 2)
    }

    static func test_oldIndexWithoutNewFieldsStillLoads() throws {
        let old = #"[{"id":"7B839A86-0000-0000-0000-000000000000","date":0,"width":10,"height":5,"scale":2}]"#
        let items = try JSONDecoder().decode([CaptureItem].self, from: Data(old.utf8))
        expect(items[0].isKept == false && items[0].note == nil && items[0].text == nil)
    }

    static func test_searchMatchesNoteAndText() {
        var item = CaptureItem(id: UUID(), date: Date(), width: 1, height: 1, scale: 1)
        item.note = "버그 화면"
        item.text = "Error 404 Not Found"
        expect(item.matches("버그"))
        expect(item.matches("not found"))
        expect(item.matches(""))
        expect(!item.matches("회의"))
    }
}

// 화면 찍기가 늦으면 기다리지 않고 시간 초과로 끝나는지, 빠르면 결과를 그대로 주는지.
extension SelfTest {
    @MainActor static func test_captureTimeout() {
        let saved = ScreenCapturer.timeout
        ScreenCapturer.timeout = 0.2
        defer { ScreenCapturer.timeout = saved }
        var slow: Result<Int, Error>?
        var fast: Result<Int, Error>?
        let started = Date()
        Task { @MainActor in
            do {
                slow = .success(try await ScreenCapturer.withTimeout {
                    try await Task.sleep(nanoseconds: 3_000_000_000)
                    return 1
                })
            } catch { slow = .failure(error) }
        }
        Task { @MainActor in
            do { fast = .success(try await ScreenCapturer.withTimeout { 7 }) } catch { fast = .failure(error) }
        }
        let deadline = Date().addingTimeInterval(2)
        while slow == nil || fast == nil, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        if case .failure(let error)? = slow {
            expect(error as? CaptureError == .timedOut, "늦으면 시간 초과")
        } else {
            expect(false, "늦은 작업이 시간 초과로 끝나지 않음")
        }
        expect(Date().timeIntervalSince(started) < 1.5, "시간 초과 뒤 바로 돌아옴")
        if case .success(let value)? = fast { expect(value == 7, "빠른 결과는 그대로") } else { expect(false, "빠른 작업 실패") }
    }

    @MainActor static func test_tabLookIgnoresText() {
        let a = CaptureItem(id: UUID(), date: Date(), width: 10, height: 10, scale: 2)
        var b = a
        b.text = "인식한 글자"
        expect(a.looksSame(as: b), "글자만 바뀌면 탭을 다시 만들지 않음")
        b.isKept = true
        expect(!a.looksSame(as: b), "★가 바뀌면 탭을 다시 만듦")
    }
}

/// 스크롤 캡처 잇기: 긴 그림을 위·아래 고정 띠가 있는 작은 화면들로 잘라 넣고, 다시 원래대로 이어지는지 본다.
@MainActor
enum SelfTest_ScrollTests {
    static func expect(_ c: @autoclosure () throws -> Bool, _ m: String = "", line: Int = #line) { SelfTest.expect(try c(), m, line: line) }
    static func require<T>(_ v: T?) throws -> T { guard let v else { throw SelfTest.Missing() }; return v }

    static let width = 120

    /// 줄마다 다른 무늬. 500..<560은 흰 줄(빈 곳).
    static func pageRow(_ row: Int) -> [UInt8] {
        (0..<width).flatMap { x -> [UInt8] in
            if (500..<560).contains(row) { return [255, 255, 255, 255] }
            let v = UInt32(truncatingIfNeeded: (row &* 2_654_435_761) ^ (x &* 40503) ^ (row * x))
            return [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), 255]
        }
    }

    static func fixedRow(_ row: Int, footer: Bool) -> [UInt8] {
        (0..<width).flatMap { x -> [UInt8] in footer ? [20, UInt8(x), UInt8(row * 7 % 256), 255] : [UInt8(row * 5 % 256), 200, UInt8(x), 255] }
    }

    static func image(_ rows: [[UInt8]]) -> CGImage? {
        var bytes = rows.flatMap { $0 }
        return bytes.withUnsafeMutableBytes { buffer -> CGImage? in
            CGContext(data: buffer.baseAddress, width: width, height: rows.count, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
    }

    /// 머리 30줄 + 페이지[offset ..< offset+250] + 꼬리 20줄
    static func frame(_ offset: Int) -> CGImage? {
        image((0..<30).map { fixedRow($0, footer: false) } + (offset..<offset + 250).map(pageRow) + (0..<20).map { fixedRow($0, footer: true) })
    }

    static func test_stitchesScrolledFrames() throws {
        let stitcher = try require(ScrollStitcher(first: try require(frame(0))))
        expect(stitcher.add(try require(frame(0))) == .same, "그대로면 움직이지 않음")
        var offset = 0
        for step in [90, 120, 60, 200, 150, 130] {
            offset += step
            expect(stitcher.add(try require(frame(offset))) == .moved(step), "\(step)줄 내림")
        }
        expect(stitcher.header == 30 && stitcher.footer == 20, "고정 띠 찾기 \(stitcher.header)/\(stitcher.footer)")
        expect(stitcher.add(try require(frame(offset + 400))) == .lost, "너무 많이 내리면 못 찾음")
        expect(stitcher.add(try require(frame(offset - 50))) == .backward, "위로 올리면 잇지 않음")
        let result = try require(stitcher.makeImage())
        let expected = try require(image((0..<30).map { fixedRow($0, footer: false) } + (0..<offset + 250).map(pageRow)
                                          + (0..<20).map { fixedRow($0, footer: true) }))
        expect(result.height == expected.height, "길이 \(result.height) = \(expected.height)")
        let a = try require(ScrollStitcher.rows(result, ignoreRight: 0)), b = try require(ScrollStitcher.rows(expected, ignoreRight: 0))
        expect(a.hashes == b.hashes, "이은 그림이 원래 페이지와 같음")

        let short = try require(ScrollStitcher(first: try require(frame(0)), maxHeight: 400))
        expect(short.add(try require(frame(200))) == .full, "최대 길이에서 멈춤")
    }
}
