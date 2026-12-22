import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Testing
@testable import DialKit

func withFolder(_ test: (URL) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Тест FormaDial " + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    try await test(folder)
}

func picture(in folder: URL) throws -> URL {
    let url = folder.appendingPathComponent("Снимок #1.png")
    let canvas = try #require(CGContext(data: nil, width: 96, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    canvas.setFillColor(red: 0.3, green: 0.25, blue: 1, alpha: 0.7)
    canvas.fillEllipse(in: CGRect(x: 4, y: 4, width: 80, height: 56))
    let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(out, try #require(canvas.makeImage()), nil)
    try #require(CGImageDestinationFinalize(out))
    return url
}

struct GraphicsTests {
    func render(_ input: URL, _ format: String) async throws -> URL {
        let job = Job(input, to: format)
        return try await job.stage { scratch, output in
            try await Graphics.convert(job, tools: .detect(), scratch: scratch, output: output, update: { _ in })
        }
    }

    @Test func writableTypesAndCollision() async throws {
        try await withFolder { folder in
            let input = try picture(in: folder)
            let original = try Data(contentsOf: input)
            for ext in Formats().targets(for: "png") {
                let output = try await render(input, ext)
                if ext == "pdf" {
                    #expect(PDFDocument(url: output)?.pageCount == 1)
                } else {
                    let source = try #require(CGImageSourceCreateWithURL(output as CFURL, nil), "Формат \(ext)")
                    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil), "Формат \(ext)")
                    #expect(image.width == 96)
                    #expect(image.height == 64)
                }
            }
            let repeated = try await render(input, "jpg")
            #expect(repeated.lastPathComponent == "Снимок #1 (2).jpg")
            #expect(try Data(contentsOf: input) == original)
        }
    }

    @Test func allPagesAndEmptyText() async throws {
        try await withFolder { folder in
            let pdf = folder.appendingPathComponent("two.pdf")
            var box = CGRect(x: 0, y: 0, width: 150, height: 90)
            let writer = try #require(CGContext(pdf as CFURL, mediaBox: &box, nil))
            for _ in 1...2 {
                writer.beginPage(mediaBox: &box)
                writer.fill(box)
                writer.endPage()
            }
            writer.closePDF()
            let pages = try await render(pdf, "png")
            #expect(try FileManager.default.contentsOfDirectory(atPath: pages.path).sorted() == ["0001.png", "0002.png"])
            await #expect(throws: ConversionError.self) { _ = try await render(pdf, "txt") }
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 2)
        }
    }

    @Test func invalidInputDoesNotLeaveFiles() async throws {
        try await withFolder { folder in
            let bad = folder.appendingPathComponent("bad.heic")
            try Data([0, 1, 2]).write(to: bad)
            await #expect(throws: ConversionError.self) { _ = try await render(bad, "png") }
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["bad.heic"])
        }
    }
}
