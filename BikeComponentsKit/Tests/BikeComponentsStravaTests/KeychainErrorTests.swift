@testable import BikeComponentsStrava
import Security
import Testing

/// `SystemTokenKeychain` itself has no unit test: a hostless test bundle on the simulator gets
/// `errSecMissingEntitlement` (-34018) from every Keychain call. Tests use `FakeTokenKeychain`.
struct `Keychain errors` {
    @Test func `a failure names the operation and the OSStatus`() {
        let error = KeychainError(operation: .update, status: errSecInteractionNotAllowed)

        #expect(error.cause == "Keychain update: errSecInteractionNotAllowed (-25308)")
        #expect(KeychainError(operation: .read, status: -1).cause == "Keychain read: OSStatus (-1)")
    }
}
