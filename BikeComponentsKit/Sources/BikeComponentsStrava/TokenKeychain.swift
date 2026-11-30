import Foundation
import Security

/// The Keychain item that holds the Strava tokens, as one value (ADR-0025). The token store
/// owns it; tests use an in-memory fake (ADR-0012).
protocol TokenKeychain: Sendable {
    /// The item's data, or `nil` when there is no item.
    func read() throws(KeychainError) -> Data?
    /// Updates the item, or adds it when there is none, so the tokens are saved together.
    func write(_ data: Data) throws(KeychainError)
    /// Deletes the item. Deleting a missing item succeeds.
    func delete() throws(KeychainError)
}

/// A Keychain call that failed: the operation and its `OSStatus` (ADR-0025).
struct KeychainError: Error, Equatable {
    enum Operation: String, Sendable {
        case read, update, add, delete
    }

    let operation: Operation
    let status: OSStatus

    /// `OSStatus` values by name, for details and logs (ADR-0016); others read as `OSStatus`.
    private static let statusNames: [OSStatus: String] = [
        errSecItemNotFound: "errSecItemNotFound",
        errSecDuplicateItem: "errSecDuplicateItem",
        errSecInteractionNotAllowed: "errSecInteractionNotAllowed",
        errSecMissingEntitlement: "errSecMissingEntitlement",
        errSecAuthFailed: "errSecAuthFailed",
        errSecDecode: "errSecDecode",
        errSecParam: "errSecParam",
        errSecAllocate: "errSecAllocate",
        errSecNotAvailable: "errSecNotAvailable",
        errSecIO: "errSecIO",
    ]

    /// The operation and the status by name and number, all public (ADR-0016).
    var cause: String {
        "Keychain \(operation.rawValue): \(Self.statusNames[status] ?? "OSStatus") (\(status))"
    }
}

/// The item in the device's Keychain: a generic password, readable after the first unlock, never
/// synchronized or migrated to another device (ADR-0009, ADR-0025).
struct SystemTokenKeychain: TokenKeychain {
    private var item: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.pintailconsultingllc.BikeComponents.strava",
            kSecAttrAccount as String: "tokens",
        ]
    }

    func read() throws(KeychainError) -> Data? {
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { throw KeychainError(operation: .read, status: errSecDecode) }
            return data
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError(operation: .read, status: status)
        }
    }

    func write(_ data: Data) throws(KeychainError) {
        let updated = SecItemUpdate(item as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        switch updated {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var added = item
            added[kSecValueData as String] = data
            added[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let status = SecItemAdd(added as CFDictionary, nil)
            guard status == errSecSuccess else { throw KeychainError(operation: .add, status: status) }
        default:
            throw KeychainError(operation: .update, status: updated)
        }
    }

    func delete() throws(KeychainError) {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(operation: .delete, status: status)
        }
    }
}
