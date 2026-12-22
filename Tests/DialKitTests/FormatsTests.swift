import Foundation
import Testing
@testable import DialKit

struct FormatsTests {
    let binary = URL(fileURLWithPath: "/example")

    @Test func variantsAndFamilies() {
        let formats = Formats(Tools(office: binary))
        #expect(!formats.targets(for: "JPEG").contains("jpg"))
        #expect(formats.targets(for: "PpTx").contains("odp"))
        #expect(!formats.targets(for: "odp").contains("docx"))
        #expect(formats.targets(for: "XLSX").contains("csv"))
        #expect(!formats.targets(for: "tif").contains("tiff"))
        #expect(formats.targets(for: "exe").isEmpty)
    }

    @Test func capabilityGates() {
        let plain = Formats(Tools(imageTypes: ["public.png", "public.jpeg"]))
        #expect(plain.targets(for: "JPEG") == ["png", "pdf"])
        #expect(plain.targets(for: "docx").isEmpty)
        #expect(plain.targets(for: "webm").isEmpty)
        #expect(!plain.targets(for: "wav").contains("mp3"))
        let extra = Formats(Tools(office: binary, ffmpeg: binary, webp: binary))
        #expect(extra.targets(for: "webm").contains("mp4"))
        #expect(extra.targets(for: "wav").contains("mp3"))
        #expect(extra.targets(for: "gif").contains("webp"))
        for family in Family.allCases {
            for source in family.base {
                let targets = extra.targets(for: source)
                #expect(!targets.contains(source))
                #expect(targets.count == Set(targets).count)
                #expect(!targets.isEmpty)
            }
        }
    }
}
