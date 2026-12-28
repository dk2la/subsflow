import SubsflowAdapters
import SubsflowCore
import Testing

/// Tests aren't signed for the Keychain, just like an unsigned build of the app. So nothing here can reach the
/// owner's items.
@Suite struct KeychainTests {
    @Test func anUnsignedBuildFailsInsteadOfLosingAPassword() throws {
        let keychain = KeychainSecrets(service: "Subsflow tests")
        let key = SecretKey.appPassword("owner@example.com")
        #expect(throws: KeychainError.notSigned) { try keychain.save(Secret("made up"), for: key) }
        #expect(try keychain.secret(key) == nil, "Nothing was kept anywhere else")
    }
}
