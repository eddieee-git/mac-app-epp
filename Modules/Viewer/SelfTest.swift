import AppKit
import EppKit
import ImageIO
import UniformTypeIdentifiers

/// `Epp --self-test`가 돌리는 이미지 보기 점검. 임시 폴더에 시험 이미지를 만들어 쓰고 지운다.
@MainActor
enum ViewerSelfTest {
    private static var failures = 0

    private static func expect(_ condition: Bool, _ name: String) {
        print(condition ? "  ✓ \(name)" : "  ✗ \(name)")
        if !condition { failures += 1 }
    }

    /// 단색 PNG를 만든다.
    private static func writeImage(_ url: URL, width: Int, height: Int) {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = context.makeImage()!
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
    }

    static func run() -> Bool {
        failures = 0
        print("번역")
        expect(Localization.english["이미지 보기"] != nil, "영어 사전 읽기")
        expect(Localization.duplicateKeys.isEmpty, "사전에 같은 키 없음 \(Localization.duplicateKeys)")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("viewer-selftest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try? FileManager.default.createDirectory(at: dir.appendingPathComponent("하위"), withIntermediateDirectories: true)
        writeImage(dir.appendingPathComponent("b.png"), width: 40, height: 20)
        writeImage(dir.appendingPathComponent("a10.png"), width: 300, height: 200)
        writeImage(dir.appendingPathComponent("a2.png"), width: 10, height: 10)
        try? Data("글".utf8).write(to: dir.appendingPathComponent("메모.txt"))
        try? Data().write(to: dir.appendingPathComponent(".숨김.png"))

        print("폴더 읽기")
        let byName = ImageFiles.list(dir, sort: ImageSort())
        expect(byName.map(\.name) == ["a2.png", "a10.png", "b.png"], "이미지만, 숫자를 아는 이름순 \(byName.map(\.name))")
        let bySizeDesc = ImageFiles.list(dir, sort: ImageSort(key: .size, ascending: false))
        expect(bySizeDesc.first?.name == "a10.png", "크기순 거꾸로")
        expect(ImageFiles.subfolders(dir).map(\.lastPathComponent) == ["하위"], "하위 폴더")
        expect(ImageFiles.count(dir) == 3, "이미지 수")
        expect(ImageSort(storage: ImageSort(key: .modified, ascending: false).storage) == ImageSort(key: .modified, ascending: false),
               "정렬 저장·읽기")

        print("이미지")
        let a10 = dir.appendingPathComponent("a10.png")
        expect(ImageFiles.thumbnail(a10, maxPixels: 60).map { max($0.width, $0.height) } == 60, "작은 그림 크기")
        let full = ImageFiles.fullImage(a10)
        expect(full?.width == 300 && full?.height == 200, "원래 크기로 열기")
        if let full {
            let turned = ImageFiles.rotated(full, quarterTurns: 1)
            expect(turned.width == 200 && turned.height == 300, "90도 돌려 보기")
            expect(ImageFiles.rotated(full, quarterTurns: 4).width == 300, "네 번 돌리면 제자리")
        }
        let info = ImageFiles.info(a10)
        expect(info.pixelWidth == 300 && info.pixelHeight == 200, "정보: 크기")
        expect(!ImageFiles.isAnimated(a10), "움직이지 않는 이미지")

        print("별표")
        expect(!ImageFiles.isStarred(a10), "처음에는 별표 없음")
        expect(ImageFiles.setStarred(true, a10) && ImageFiles.isStarred(a10), "별표 붙이기(Finder 태그)")
        expect(ImageFiles.setStarred(false, a10) && !ImageFiles.isStarred(a10), "별표 빼기")

        print("조심할 파일 표시")
        let qName = ImageFiles.quarantineName
        let qValue = Data("0082;6b10f8a2;Preview;".utf8)
        for name in ["a2.png", "메모.txt"] {
            let path = dir.appendingPathComponent(name).path
            _ = qValue.withUnsafeBytes { setxattr(path, qName, $0.baseAddress, qValue.count, 0, 0) }
        }
        expect(ImageFiles.hasQuarantine(dir.appendingPathComponent("a2.png")), "시험 표시 붙이기")
        expect(ImageFiles.clearQuarantine(in: dir) == 1, "이미지 하나만 지움")
        expect(!ImageFiles.hasQuarantine(dir.appendingPathComponent("a2.png")), "이미지 표시 지워짐")
        expect(ImageFiles.hasQuarantine(dir.appendingPathComponent("메모.txt")), "이미지 아닌 파일은 그대로")

        print("넘기기")
        let suite = "viewer-selftest-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let settings = ViewerSettings(defaults: defaults)
        let model = ViewerModel(settings: settings)
        model.open(folder: dir)
        expect(model.files.count == 3 && model.index == 0, "폴더를 열면 첫 이미지")
        model.next(); model.next(); model.next()
        expect(model.index == 2, "마지막에서 멈춤")
        model.first()
        expect(model.index == 0, "첫 이미지로")
        model.open(file: dir.appendingPathComponent("b.png"))
        expect(model.current?.name == "b.png", "파일을 열면 그 이미지부터")
        model.setSort(ImageSort(key: .name, ascending: false))
        expect(model.current?.name == "b.png" && model.index == 0, "정렬을 바꿔도 보던 이미지 그대로")
        expect(settings.sort(for: dir).ascending == false, "폴더마다 정렬 기억")
        expect(settings.lastFolder == dir.standardizedFileURL.path, "마지막 폴더 기억")
        expect(settings.quarantineFolders.contains(dir.standardizedFileURL), "연 폴더는 표시 지우기 목록에")
        expect(settings.clearQuarantine == false, "표시 지우기는 기본 끔")
        _ = ImageFiles.setStarred(true, dir.appendingPathComponent("a2.png"))
        model.reload()
        model.showStarredOnly = true
        expect(model.files.map(\.name) == ["a2.png"], "별표한 것만 보기")
        model.showStarredOnly = false
        model.windowClosed()

        print("즐겨찾기")
        settings.addFavorite(dir)
        settings.addFavorite(dir)
        expect(settings.favorites == [dir.standardizedFileURL.path], "같은 폴더는 한 번만")
        settings.removeFavorite(dir.standardizedFileURL.path)
        expect(settings.favorites.isEmpty, "빼기")

        print(failures == 0 ? "이미지 보기 점검 통과" : "이미지 보기 점검 실패 \(failures)개")
        return failures == 0
    }
}
