import Combine
import Foundation
import Security

struct CarPlayWiFiPreset: Codable, Equatable, Identifiable {
    let id: UUID
    let name: String
    let ssid: String
    let password: String
    let channel: UInt8

    var isOpen: Bool { password.isEmpty }
}

@MainActor final class CarPlayWiFiPresets: ObservableObject {
    @Published private(set) var items: [CarPlayWiFiPreset] = []
    @Published private(set) var error: String?
    private let service: String

    init(service: String = "local.nineride.carplay.wifi-presets") { self.service = service }

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "presets"]
    }

    func reload() {
        do {
            items = try read()
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    @discardableResult
    func save(id: UUID? = nil, name: String, ssid: String, password: String, channel: UInt8) throws -> CarPlayWiFiPreset {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
        guard !name.isEmpty else { throw Failure.emptyName }
        let network = try AccessoryMessages.WiFi(ssid: ssid, password: password, channel: channel)
        var records = try read()
        guard !records.contains(where: { $0.id != id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
            throw Failure.nameInUse
        }
        let record = CarPlayWiFiPreset(id: id ?? UUID(), name: name, ssid: network.ssid,
                                       password: network.password, channel: network.channel)
        if let index = records.firstIndex(where: { $0.id == record.id }) { records[index] = record }
        else { records.append(record) }
        try write(records)
        return record
    }

    func remove(_ id: UUID) throws {
        let remaining = try read().filter { $0.id != id }
        if remaining.isEmpty {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain(status) }
            items = []
            error = nil
        } else {
            try write(remaining)
        }
    }

    private func read() throws -> [CarPlayWiFiPreset] {
        var lookup = query
        lookup[kSecReturnData] = true
        lookup[kSecMatchLimit] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &value)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        guard let data = value as? Data,
              let records = try? JSONDecoder().decode([CarPlayWiFiPreset].self, from: data) else {
            throw Failure.unreadable
        }
        return records
    }

    private func write(_ records: [CarPlayWiFiPreset]) throws {
        let data = try JSONEncoder().encode(records)
        let update: [CFString: Any] = [kSecValueData: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var item = query.merging(update) { _, new in new }
            item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let inserted = SecItemAdd(item as CFDictionary, nil)
            guard inserted == errSecSuccess else { throw Failure.keychain(inserted) }
        } else if status != errSecSuccess {
            throw Failure.keychain(status)
        }
        items = records
        error = nil
    }

    private enum Failure: LocalizedError {
        case emptyName, nameInUse, unreadable, keychain(OSStatus)

        var errorDescription: String? {
            switch self {
            case .emptyName: return "请输入预设名称"
            case .nameInUse: return "该预设名称已存在"
            case .unreadable: return "无法读取已保存的 Wi-Fi 预设"
            case .keychain(let status): return "无法访问 Wi-Fi 预设钥匙串（\(status)）"
            }
        }
    }
}
