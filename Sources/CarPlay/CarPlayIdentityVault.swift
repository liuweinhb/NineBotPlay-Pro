import Foundation
import Security

/// Stores the checked identity as one Keychain item. Updates are atomic and an
/// invalid import never replaces the working identity.
enum CarPlayIdentityVault {
    private static let service = "local.nineride.carplay.mfi"
    private static let account = "accessory-identity"
    private static let filenames = Set(["certificate.p7b", "leaf.cer", "private.x963"])
    private static var bundledDirectory: URL {
        Bundle.main.bundleURL.appendingPathComponent("AccessoryIdentity", isDirectory: true)
    }

    static var hasBundledIdentity: Bool {
        FileManager.default.fileExists(atPath: bundledDirectory.path)
    }
    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    static func importFiles(_ urls: [URL]) throws {
        let names = urls.map { $0.lastPathComponent.lowercased() }
        guard urls.count == filenames.count, Set(names) == filenames else { throw VaultError.files }
        let values = try readFiles(Array(zip(names, urls)))
        _ = try identity(values)
        let payload = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        let attributes: [CFString: Any] = [kSecValueData: payload, kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let updated = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updated == errSecItemNotFound {
            let status = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
            guard status == errSecSuccess else { throw VaultError.keychain(status) }
        } else if updated != errSecSuccess {
            throw VaultError.keychain(updated)
        }
    }

    private static func readFiles(_ files: [(String, URL)]) throws -> [String: Data] {
        var values: [String: Data] = [:]
        for (name, url) in files {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard info.isRegularFile == true, let size = info.fileSize, (1...65_536).contains(size) else {
                throw VaultError.files
            }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            guard let data = try handle.read(upToCount: 65_537), (1...65_536).contains(data.count) else {
                throw VaultError.files
            }
            values[name] = data
        }
        return values
    }

    static func load() throws -> AccessoryIdentity {
        if hasBundledIdentity {
            let urls = filenames.map { ($0, bundledDirectory.appendingPathComponent($0)) }
            return try identity(readFiles(urls))
        }
        var lookup = query
        lookup[kSecReturnData] = true
        lookup[kSecMatchLimit] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &value)
        guard status != errSecItemNotFound else { throw VaultError.missing }
        guard status == errSecSuccess, let data = value as? Data else { throw VaultError.keychain(status) }
        guard let fields = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Data] else {
            throw VaultError.files
        }
        return try identity(fields)
    }

    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound { throw VaultError.keychain(status) }
    }

    private static func identity(_ fields: [String: Data]) throws -> AccessoryIdentity {
        guard let chain = fields["certificate.p7b"], let leaf = fields["leaf.cer"],
              let key = fields["private.x963"] else { throw VaultError.files }
        do { return try AccessoryIdentity(certificateChain: chain, leafCertificate: leaf, privateKeyX963: key) }
        catch { throw VaultError.mismatch }
    }

    enum VaultError: LocalizedError {
        case files, mismatch, missing, keychain(OSStatus)
        var errorDescription: String? {
            switch self {
            case .files: return "请一次选齐 certificate.p7b、leaf.cer 和 private.x963"
            case .mismatch: return "证书或私钥格式无效，或两者不匹配"
            case .missing: return "请先导入配件认证文件"
            case .keychain(let status): return "无法访问设备钥匙串（\(status)）"
            }
        }
    }
}
