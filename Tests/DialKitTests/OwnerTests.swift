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

extension OwnerTests {
    @Test func licensedGroupFromFinderSelection() async throws {
        try await withFolder { folder in
            let first = try picture(in: folder)
            let second = folder.appendingPathComponent("Второе фото.png")
            try FileManager.default.copyItem(at: first, to: second)
            let converter = Converter()
            let tiff = try await converter.convert(Job(first, to: "tiff"))
            let selection = QuickSelection.anchored(at: second, selected: [first, second, tiff])
            let batch = try QuickSelection(selection).batch(to: "jpg")
            let result = await batch.run(started: { _, _ in }, convert: { try await converter.convert($0) })
            #expect(result.outputs.count == 3)
            #expect(result.errors.isEmpty)
            #expect(Set(result.outputs).count == 3)
            #expect(result.outputs[2].lastPathComponent == "Снимок #1 (2).jpg")
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 6)
        }
    }
}
