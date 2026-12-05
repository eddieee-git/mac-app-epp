import Foundation

public extension UserDefaults {
    /// 시험용 저장소 이름. `UserDefaults(suiteName:)`에 그냥 이름을 주면 ~/Library/Preferences에
    /// `<이름>.plist`가 생기고, 값을 지워도 macOS(cfprefsd)가 빈 파일을 남겨 시험할 때마다 쌓였다.
    /// 임시 폴더 안 경로를 이름으로 주면 파일이 그 폴더에 생긴다(macOS가 알아서 비운다).
    static func testSuiteName(_ prefix: String) -> String {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("epp-test-defaults", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(prefix)-\(UUID().uuidString)").path
    }

    /// 시험용 저장소의 값과 파일을 지운다.
    static func removeTestSuite(_ name: String) {
        UserDefaults.standard.removePersistentDomain(forName: name)
        try? FileManager.default.removeItem(atPath: name + ".plist")
    }
}
