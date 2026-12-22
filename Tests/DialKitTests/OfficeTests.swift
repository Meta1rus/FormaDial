import Foundation
import PDFKit
import Testing
@testable import DialKit

@Suite(.enabled(if: Tools.detect().office != nil), .serialized)
struct OfficeTests {
    private func export(_ input: URL, _ ext: String) async throws -> URL {
        let tool = try #require(Tools.detect().office)
        let job = Job(input, to: ext)
        return try await job.stage { scratch, output in
            try await Office.convert(job, using: tool, scratch: scratch, output: output)
        }
    }

    @Test func textWithUnicodeAndMarkdown() async throws {
        try await withFolder { folder in
            let input = folder.appendingPathComponent("-Тезисы отчёта.txt")
            let phrase = "Проверка конвертации № 1"
            try phrase.write(to: input, atomically: true, encoding: .utf8)
            var current = input
            for ext in ["docx", "odt", "doc", "rtf", "md", "txt"] {
                current = try await export(current, ext)
            }
            #expect(try String(contentsOf: current, encoding: .utf8).contains(phrase))
            let pdf = try await export(input, "pdf")
            #expect(PDFDocument(url: pdf)?.string?.contains(phrase) == true)
        }
    }

    @Test func tabularRoundtrip() async throws {
        try await withFolder { folder in
            let input = folder.appendingPathComponent("Результаты.csv")
            try "Город,Баллы\nПермь,42\n".write(to: input, atomically: true, encoding: .utf8)
            var current = input
            for ext in ["xlsx", "xls", "ods", "tsv"] { current = try await export(current, ext) }
            #expect(try String(contentsOf: current, encoding: .utf8).contains("Пермь\t42"))
            let csv = try await export(current, "csv")
            #expect(try String(contentsOf: csv, encoding: .utf8).contains("Пермь,42"))
        }
    }

    @Test func slideShowRoundtrip() async throws {
        let slide = """
        <?xml version="1.0" encoding="UTF-8"?>
        <office:document xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
           xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0"
           xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
           xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0"
           office:mimetype="application/vnd.oasis.opendocument.presentation" office:version="1.3">
           <office:body><office:presentation><draw:page draw:name="Первый">
             <draw:frame svg:x="2cm" svg:y="2cm" svg:width="18cm" svg:height="3cm">
             <draw:text-box><text:p>Слайд FormaDial</text:p></draw:text-box>
             </draw:frame>
           </draw:page></office:presentation></office:body>
        </office:document>
        """
        try await withFolder { folder in
            var current = folder.appendingPathComponent("Слайды.fodp")
            try slide.write(to: current, atomically: true, encoding: .utf8)
            for ext in ["pptx", "odp", "ppt", "ppsx", "pps", "pdf"] {
                current = try await export(current, ext)
            }
            let document = try #require(PDFDocument(url: current))
            #expect(document.pageCount == 1)
            #expect(document.string?.contains("FormaDial") == true)
        }
    }
}
