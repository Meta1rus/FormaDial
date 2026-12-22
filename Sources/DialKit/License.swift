import Foundation
import CryptoKit

public struct License: Decodable, Equatable, Sendable {
    public enum Tier: String, Decodable, Sendable {
        case owner, personal, corporate
        public var title: String {
            switch self {
            case .owner: "Владелец"
            case .personal: "Личная"
            case .corporate: "Корпоративная"
            }
        }
    }

    private struct Envelope: Decodable {
        let payload: Data
        let signature: Data
    }

    let product: String
    let version: Int
    public let id: UUID
    public let tier: Tier
    public let holder: String
    public let issued: Int

    private static let publicKey = "ZuN9He7aoqQslfFn5+nCsSjCZD9A8R/RYM0aJs9LQtY="
    private static let invalid = ConversionError("Лицензия не прошла проверку. Выберите исходный файл .fdlicense для FormaDial.")

    static func verify(_ data: Data, key: Curve25519.Signing.PublicKey) throws -> License {
        let decoder = JSONDecoder()
        guard data.count <= 16384, let env = try? decoder.decode(Envelope.self, from: data),
              key.isValidSignature(env.signature, for: env.payload),
              let license = try? decoder.decode(License.self, from: env.payload),
              license.product == "FormaDial", license.version == 1,
              !license.holder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              license.holder.count <= 160, license.holder.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw invalid }
        return license
    }

    private static var installed: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/FormaDial/active.fdlicense")
    }

    public static func read(from file: URL? = nil, install: Bool = false) throws -> License {
        let url = file ?? installed
        let fileInfo = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard fileInfo.isRegularFile == true, (fileInfo.fileSize ?? Int.max) <= 16384,
              let key = Data(base64Encoded: publicKey) else { throw invalid }
        let bytes = try Data(contentsOf: url)
        let license = try verify(bytes, key: .init(rawRepresentation: key))
        if install && url != installed {
            let folder = installed.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try bytes.write(to: installed, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: installed.path)
        }
        return license
    }
}
