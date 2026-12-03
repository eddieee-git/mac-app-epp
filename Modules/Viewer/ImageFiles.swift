import AppKit
import ImageIO
import UniformTypeIdentifiers

/// 폴더 안 이미지 하나
struct ImageFile: Identifiable, Hashable {
    let url: URL
    let name: String
    let created: Date
    let modified: Date
    let size: Int
    let kind: String
    var id: URL { url }
}

/// 폴더 읽기·정렬·이미지 열기. 파일을 고치지 않는다(별표 태그와 휴지통으로 보내기만 예외).
enum ImageFiles {
    /// 별표로 쓰는 Finder 태그. Finder에서도 이 태그로 모아 볼 수 있다.
    static let starTag = "Epp ★"

    static func isImage(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return false }
        return type.conforms(to: .image)
    }

    /// 폴더 안 이미지(숨긴 파일 제외, 하위 폴더 제외)를 정렬해서 돌려준다.
    static func list(_ folder: URL, sort: ImageSort) -> [ImageFile] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .creationDateKey, .contentModificationDateKey, .fileSizeKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                                       options: [.skipsHiddenFiles]) else { return [] }
        let files = urls.compactMap { url -> ImageFile? in
            guard isImage(url), let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { return nil }
            return ImageFile(url: url, name: url.lastPathComponent,
                             created: values.creationDate ?? .distantPast,
                             modified: values.contentModificationDate ?? .distantPast,
                             size: values.fileSize ?? 0, kind: url.pathExtension.lowercased())
        }
        return sorted(files, by: sort)
    }

    static func sorted(_ files: [ImageFile], by sort: ImageSort) -> [ImageFile] {
        let byName: (ImageFile, ImageFile) -> Bool = { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let ordered = files.sorted { a, b in
            switch sort.key {
            case .name: return byName(a, b)
            case .created: return a.created == b.created ? byName(a, b) : a.created < b.created
            case .modified: return a.modified == b.modified ? byName(a, b) : a.modified < b.modified
            case .size: return a.size == b.size ? byName(a, b) : a.size < b.size
            case .kind: return a.kind == b.kind ? byName(a, b) : a.kind < b.kind
            }
        }
        return sort.ascending ? ordered : ordered.reversed()
    }

    /// 하위 폴더(숨긴 것·패키지 제외), 이름순
    static func subfolders(_ folder: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                                       options: [.skipsHiddenFiles]) else { return [] }
        return urls.filter {
            let values = try? $0.resourceValues(forKeys: Set(keys))
            return values?.isDirectory == true && values?.isPackage != true
        }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// 폴더 안 이미지 수(목록 옆 숫자)
    static func count(_ folder: URL) -> Int {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]))?
            .filter(isImage).count ?? 0
    }

    // MARK: 이미지 열기

    /// 이미지 줄의 작은 그림. 사진 방향(EXIF)을 맞춘다.
    static func thumbnail(_ url: URL, maxPixels: Int = 240) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// 크게 볼 이미지: 원래 크기 그대로, 사진 방향(EXIF)을 맞춘다.
    static func fullImage(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        let width = props[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        if orientation == 1 { return CGImageSourceCreateImageAtIndex(source, 0, nil) }
        // 방향을 돌려야 하는 사진은 원래 크기의 "썸네일"로 만들면 ImageIO가 돌려 준다.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height, 1),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// 움직이는 GIF·PNG인지(그때는 NSImage로 보여 줘야 움직인다)
    static func isAnimated(_ url: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return false }
        return CGImageSourceGetCount(source) > 1
    }

    /// 90도씩 돌린 이미지(보기만 돌리고 파일은 그대로)
    static func rotated(_ image: CGImage, quarterTurns: Int) -> CGImage {
        let turns = ((quarterTurns % 4) + 4) % 4
        guard turns != 0 else { return image }
        let swap = turns % 2 == 1
        let w = swap ? image.height : image.width, h = swap ? image.width : image.height
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        context.translateBy(x: CGFloat(w) / 2, y: CGFloat(h) / 2)
        context.rotate(by: -CGFloat(turns) * .pi / 2)
        context.draw(image, in: CGRect(x: -CGFloat(image.width) / 2, y: -CGFloat(image.height) / 2,
                                       width: CGFloat(image.width), height: CGFloat(image.height)))
        return context.makeImage() ?? image
    }

    // MARK: 정보

    struct Info {
        var pixelWidth = 0
        var pixelHeight = 0
        var taken: Date?
        var camera: String?
        var lens: String?
        var exposure: String?
        var latitude: Double?
        var longitude: Double?
    }

    static func info(_ url: URL) -> Info {
        var info = Info()
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return info }
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        let w = props[kCGImagePropertyPixelWidth] as? Int ?? 0, h = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        // 5~8은 90도 돌아간 사진이라 가로세로가 바뀐다.
        (info.pixelWidth, info.pixelHeight) = (5...8).contains(orientation) ? (h, w) : (w, h)

        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        if let taken = exif[kCGImagePropertyExifDateTimeOriginal] as? String ?? tiff[kCGImagePropertyTIFFDateTime] as? String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
            info.taken = formatter.date(from: taken)
        }
        let make = (tiff[kCGImagePropertyTIFFMake] as? String)?.trimmingCharacters(in: .whitespaces)
        let model = (tiff[kCGImagePropertyTIFFModel] as? String)?.trimmingCharacters(in: .whitespaces)
        if let model {
            info.camera = make.map { model.hasPrefix($0) ? model : "\($0) \(model)" } ?? model
        }
        info.lens = exif[kCGImagePropertyExifLensModel] as? String
        var parts: [String] = []
        if let f = exif[kCGImagePropertyExifFNumber] as? Double { parts.append(String(format: "f/%.1f", f)) }
        if let t = exif[kCGImagePropertyExifExposureTime] as? Double, t > 0 {
            parts.append(t >= 1 ? String(format: "%.1fs", t) : "1/\(Int((1 / t).rounded()))s")
        }
        if let iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first { parts.append("ISO \(iso)") }
        if let focal = exif[kCGImagePropertyExifFocalLength] as? Double { parts.append(String(format: "%.0fmm", focal)) }
        info.exposure = parts.isEmpty ? nil : parts.joined(separator: "  ")

        if let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
           let lat = gps[kCGImagePropertyGPSLatitude] as? Double, let lon = gps[kCGImagePropertyGPSLongitude] as? Double {
            info.latitude = (gps[kCGImagePropertyGPSLatitudeRef] as? String) == "S" ? -lat : lat
            info.longitude = (gps[kCGImagePropertyGPSLongitudeRef] as? String) == "W" ? -lon : lon
        }
        return info
    }

    // MARK: 별표(Finder 태그)

    static func isStarred(_ url: URL) -> Bool {
        ((try? url.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []).contains(starTag)
    }

    // MARK: 조심할 파일 표시

    static let quarantineName = "com.apple.quarantine"

    static func hasQuarantine(_ url: URL) -> Bool {
        getxattr(url.path, quarantineName, nil, 0, 0, XATTR_NOFOLLOW) >= 0
    }

    /// 폴더 바로 안의 이미지 파일에서만 표시를 지운다(하위 폴더·이미지 아닌 파일·링크는 건드리지 않는다). 지운 수를 돌려준다.
    @discardableResult
    static func clearQuarantine(in folder: URL) -> Int {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .contentTypeKey]
        guard let items = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return 0 }
        var cleared = 0
        for url in items {
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true, values.isSymbolicLink != true, isImage(url),
                  hasQuarantine(url) else { continue }
            if removexattr(url.path, quarantineName, XATTR_NOFOLLOW) == 0 { cleared += 1 }
        }
        return cleared
    }

    @discardableResult
    static func setStarred(_ starred: Bool, _ url: URL) -> Bool {
        var tags = (try? url.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
        tags.removeAll { $0 == starTag }
        if starred { tags.append(starTag) }
        do {
            try (url as NSURL).setResourceValue(tags, forKey: .tagNamesKey)
            return true
        } catch {
            return false
        }
    }
}

/// 이미지 줄의 작은 그림을 한 번 만들면 기억해 둔다.
final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSURL, NSImage>()
    private let queue = DispatchQueue(label: "epp.viewer.thumbnails", qos: .userInitiated, attributes: .concurrent)

    init() { cache.countLimit = 600 }

    func cached(_ url: URL) -> NSImage? { cache.object(forKey: url as NSURL) }

    func load(_ url: URL, completion: @escaping @MainActor (NSImage?) -> Void) {
        if let image = cached(url) {
            MainActor.assumeIsolated { completion(image) }
            return
        }
        queue.async { [cache] in
            let image = ImageFiles.thumbnail(url).map { NSImage(cgImage: $0, size: .zero) }
            if let image { cache.setObject(image, forKey: url as NSURL) }
            DispatchQueue.main.async { completion(image) }
        }
    }

    func forget(_ url: URL) { cache.removeObject(forKey: url as NSURL) }
}
