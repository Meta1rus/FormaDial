import Foundation
import ImageIO
import Testing
@testable import DialKit

struct QuickSelectionTests {
    let formats = Formats(Tools(office: URL(fileURLWithPath: "/office"),
                                imageTypes: ["public.png", "public.jpeg", "public.tiff"]))
    func files(_ names: String...) -> [URL] { names.map { URL(fileURLWithPath: "/example/" + $0) } }

    @Test func anchorMatters() {
        let items = files("a.png", "b.jpg", "c.tiff")
        for item in items { #expect(QuickSelection.anchored(at: item, selected: items) == items) }
        let other = files("other.png")[0]
        #expect(QuickSelection.anchored(at: other, selected: items) == [other])
        #expect(QuickSelection.anchored(at: other, selected: []) == [other])
    }

    @Test func sharedTargets() throws {
        let mixed = try QuickSelection(files("a.txt", "b.pptx", "c.png"), formats: formats)
        #expect(mixed.choices == ["pdf"])
        #expect(try mixed.batch(to: "pdf").jobs.count == 3)
        #expect(throws: ConversionError.self) { _ = try mixed.batch(to: "docx") }
        #expect(throws: ConversionError.self) { _ = try QuickSelection(files("a.png", "b.mov"), formats: formats) }
        #expect(throws: ConversionError.self) { _ = try QuickSelection(files("a.png", "b.exe"), formats: formats) }
        #expect(throws: ConversionError.self) { _ = try QuickSelection([], formats: formats) }
    }

    @Test func deduplicateAndLeaveMatchingInputsUntouched() throws {
        let items = files("a.png", "b.JPEG", "b.JPEG", "c.tiff")
        let selection = try QuickSelection(items, formats: formats)
        #expect(selection.files.count == 3)
        #expect(Set(selection.choices) == ["jpg", "png", "tiff", "pdf"])
        let batch = try selection.batch(to: "jpg")
        #expect(batch.jobs.map(\.source) == [items[0], items[3]])
        #expect(batch.unchanged == 1)
        let uniform = try QuickSelection(files("one.jpeg", "two.jpg"), formats: formats)
        #expect(!uniform.choices.contains("jpg"))
    }

    @Test func conversionContinuesAfterBadFile() async throws {
        try await withFolder { folder in
            let fm = FileManager.default
            let first = try picture(in: folder)
            let second = folder.appendingPathComponent("Второй.png")
            let bad = folder.appendingPathComponent("Ошибка.png")
            try fm.copyItem(at: first, to: second)
            try Data([1]).write(to: bad)
            let converter = Converter()
            let batch = try QuickSelection([first, bad, second]).batch(to: "tiff")
            let result = await batch.run(started: { _, _ in }, convert: { try await converter.run($0) })
            #expect(result.errors.count == 1)
            #expect(result.errors.first?.contains("Ошибка.png") == true)
            #expect(result.outputs.count == 2)
            for url in result.outputs {
                #expect(url.deletingLastPathComponent().path == folder.path)
                let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
                #expect(CGImageSourceGetType(source) as String? == "public.tiff")
            }
            #expect(try fm.contentsOfDirectory(atPath: folder.path).count == 5)
        }
    }

    @Test func cancellationStopsRemainingFiles() async throws {
        let batch = try QuickSelection(files("a.png", "b.png", "c.png"), formats: formats).batch(to: "jpg")
        var count = 0
        let result = await batch.run(started: { index, _ in count = index }) { job in
            if count == 2 { throw CancellationError() }
            return job.source.deletingPathExtension().appendingPathExtension("jpg")
        }
        #expect(count == 2)
        #expect(result.cancelled)
        #expect(result.outputs.count == 1)
        #expect(result.errors.isEmpty)
    }
}
