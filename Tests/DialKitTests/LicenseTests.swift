import Foundation
import CryptoKit
import Testing
@testable import DialKit

struct LicenseTests {
    @Test(arguments: ["personal", "corporate"])
    func paidTiers(_ tier: String) throws {
        let key = Curve25519.Signing.PrivateKey()
        let bytes = try JSONSerialization.data(withJSONObject: [
            "product": "FormaDial", "version": 1, "id": UUID().uuidString, "tier": tier,
            "holder": "Проверка", "issued": 1
        ] as [String: Any])
        let signature = try key.signature(for: bytes)
        func envelope(_ payload: Data) throws -> Data {
            try JSONEncoder().encode(["payload": payload, "signature": signature])
        }
        let data = try envelope(bytes)
        let license = try License.verify(data, key: key.publicKey)
        #expect(license.tier.rawValue == tier)
        #expect(license.holder == "Проверка")
        #expect(throws: ConversionError.self) {
            _ = try License.verify(data, key: Curve25519.Signing.PrivateKey().publicKey)
        }
        let altered = try envelope(bytes + Data([32]))
        #expect(throws: ConversionError.self) { _ = try License.verify(altered, key: key.publicKey) }
    }
}
