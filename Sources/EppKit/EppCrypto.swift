import CryptoKit
import Foundation
import Security

/// 기능이 디스크에 두는 개인 데이터(클립보드 기록 등)를 암호화한다(AES-GCM).
/// 열쇠는 기능마다 하나씩 만들어 로그인 키체인의 항목 하나("Epp keys")에 함께 둔다. 데이터 폴더만 복사되거나 백업(Time Machine 등)에서 꺼내져도 읽을 수 없다.
///
/// 새로 만드는 키는 Epp가 인증서("Epp Local Signing")로 서명돼 있으면 **Epp만** 묻지 않고 읽게 한다
/// (키체인이 앱의 서명 조건 = 번들 ID + 인증서를 기억하므로 다시 빌드·업데이트해도 그대로 읽는다).
/// 임시 서명이면 빌드마다 서명이 바뀌어 매번 키체인 암호를 묻게 되므로, 이 Mac의 내 계정으로 도는 모든 앱이 읽게 둔다.
public struct EppCrypto: Sendable {
    /// 암호화한 파일 맨 앞 표시. 이 표시가 없으면 예전 평문 파일로 보고 그대로 읽는다.
    static let magic = Data("EPPENC1".utf8)

    public enum Failure: Error {
        case noKey, keychain(OSStatus), malformed
    }

    private let service: String
    private let account: String
    private let fixedKey: SymmetricKey?

    /// service: 키체인 서비스(보통 번들 ID — Epp와 Epp Dev가 따로), account: 기능마다 다른 이름(예: "keepy-history")
    /// 번들 ID가 없으면(.build/debug/Epp --self-test 등) 실제 Epp 열쇠와 섞이지 않게 따로 둔다.
    public init(service: String = Bundle.main.bundleIdentifier ?? "com.eddieee.Epp.unbundled", account: String) {
        self.service = service
        self.account = account
        fixedKey = nil
    }

    /// 점검용: 키체인을 쓰지 않고 이 키를 쓴다.
    public init(testKey: SymmetricKey) {
        service = ""
        account = ""
        fixedKey = testKey
    }

    public static func isEncrypted(_ data: Data) -> Bool {
        data.starts(with: magic)
    }

    public func encrypt(_ plain: Data) throws -> Data {
        guard let combined = try AES.GCM.seal(plain, using: key(createIfMissing: true)).combined else {
            throw Failure.malformed
        }
        return Self.magic + combined
    }

    /// 암호화한 데이터면 풀고, 예전 평문이면 그대로 돌려준다.
    public func decrypt(_ data: Data) throws -> Data {
        guard Self.isEncrypted(data) else { return data }
        let box = try AES.GCM.SealedBox(combined: data.dropFirst(Self.magic.count))
        return try AES.GCM.open(box, using: key(createIfMissing: false))
    }

    // MARK: - 키

    /// 모든 기능의 열쇠를 함께 담는 키체인 항목 이름. 열쇠마다 항목을 따로 두면
    /// 새 빌드(업데이트)마다 항목 수만큼 키체인이 묻는다(Apple 인증서가 없어 빌드 지문으로 허용을 기억하므로).
    /// 하나에 모으면 한 번만 묻는다.
    static let ringAccount = "epp-keys"

    nonisolated(unsafe) private static var cache: [String: SymmetricKey] = [:]
    /// 서비스마다 읽어 온 열쇠 묶음(account → 32바이트)
    nonisolated(unsafe) private static var rings: [String: [String: Data]] = [:]
    private static let lock = NSLock()

    private func key(createIfMissing: Bool) throws -> SymmetricKey {
        if let fixedKey { return fixedKey }
        let cacheKey = service + "/" + account
        Self.lock.lock()
        defer { Self.lock.unlock() }
        if let cached = Self.cache[cacheKey] { return cached }

        var ring = try loadRing()
        if let data = ring.keys[account], data.count == 32 {
            return remember(data)
        }
        // 예전에 따로 두던 열쇠가 있으면 묶음으로 옮기고 지운다(데이터는 같은 열쇠라 다시 암호화하지 않는다).
        if let legacy = try readItem(account: account) {
            ring.keys[account] = legacy
            try saveRing(ring)
            deleteItem(account: account)
            return remember(legacy)
        }
        guard createIfMissing else { throw Failure.noKey }
        let data = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        ring.keys[account] = data
        try saveRing(ring)
        return remember(data)
    }

    private func remember(_ data: Data) -> SymmetricKey {
        let key = SymmetricKey(data: data)
        Self.cache[service + "/" + account] = key
        return key
    }

    private struct Ring {
        var keys: [String: Data]
        /// 키체인에 이미 항목이 있는지(있으면 고치고, 없으면 새로 넣는다)
        var exists: Bool
    }

    private func loadRing() throws -> Ring {
        if let keys = Self.rings[service] { return Ring(keys: keys, exists: true) }
        guard let data = try readItem(account: Self.ringAccount) else { return Ring(keys: [:], exists: false) }
        guard let keys = try? PropertyListDecoder().decode([String: Data].self, from: data) else { throw Failure.malformed }
        Self.rings[service] = keys
        return Ring(keys: keys, exists: true)
    }

    private func saveRing(_ ring: Ring) throws {
        let data = try PropertyListEncoder().encode(ring.keys)
        let match: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: Self.ringAccount,
        ]
        var status: OSStatus
        if ring.exists {
            status = SecItemUpdate(match as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        } else {
            var add = match
            add[kSecValueData as String] = data
            add[kSecAttrLabel as String] = "Epp keys"
            if let access = Self.makeAccess(label: "Epp keys") { add[kSecAttrAccess as String] = access }
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        Self.rings[service] = ring.keys
    }

    /// 키체인 항목 하나의 내용. 없으면 nil.
    private func readItem(account: String) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Failure.keychain(status) }
        return data
    }

    private func deleteItem(account: String) {
        let match: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(match as CFDictionary)
    }

    // MARK: - 백업(데이터 모두 내보내기)

    /// 이 열쇠의 원본 바이트. 없으면 nil. 백업 파일에 넣을 때만 쓰고, 백업 파일은 암호로 다시 암호화한다.
    public func exportKey() -> Data? {
        if let fixedKey { return fixedKey.withUnsafeBytes { Data($0) } }
        return (try? key(createIfMissing: false)).map { $0.withUnsafeBytes { Data($0) } }
    }

    /// 백업에서 꺼낸 열쇠로 바꾼다(있던 열쇠는 버린다). 새 Mac에서 예전 기록을 열 수 있게 한다.
    public func importKey(_ data: Data) throws {
        guard fixedKey == nil, data.count == 32 else { throw Failure.malformed }
        Self.lock.lock()
        defer { Self.lock.unlock() }
        var ring = try loadRing()
        ring.keys[account] = data
        try saveRing(ring)
        deleteItem(account: account)
        Self.cache[service + "/" + account] = SymmetricKey(data: data)
    }

    /// 인증서로 서명돼 있으면 이 앱만, 임시 서명이면 모든 앱(nil 목록)이 묻지 않고 읽는 접근 권한.
    private static func makeAccess(label: String) -> SecAccess? {
        var trusted: CFArray?
        if isCertificateSigned {
            var me: SecTrustedApplication?
            if SecTrustedApplicationCreateFromPath(nil, &me) == errSecSuccess, let me {
                trusted = [me] as CFArray
            }
        }
        var access: SecAccess?
        guard SecAccessCreate(label as CFString, trusted, &access) == errSecSuccess else { return nil }
        return access
    }

    /// 지금 도는 Epp가 임시 서명이 아니라 인증서로 서명됐는지
    public static var isCertificateSigned: Bool {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any]
        else { return false }
        let certificates = dict[kSecCodeInfoCertificates as String] as? [Any] ?? []
        return !certificates.isEmpty
    }
}
