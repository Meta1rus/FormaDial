import Foundation
import Testing
@testable import DialKit

@Suite(.enabled(if: ProcessInfo.processInfo.environment["FORMADIAL_CHECK_INSTALLATION"] == "1"))
struct OwnerTests {
    @Test func installedLicensePermitsConversion() async throws {
        _ = try License.read()
        try await withFolder { folder in
            let source = try picture(in: folder)
            let output = try await Converter().convert(Job(source, to: "jpg"))
            #expect(FileManager.default.fileExists(atPath: output.path))
        }
    }
}
