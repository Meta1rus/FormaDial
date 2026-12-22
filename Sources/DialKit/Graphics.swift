import CoreGraphics
import Foundation
import ImageIO
import PDFKit

enum Graphics {
    static let damaged = ConversionError("Не удалось прочитать изображение. Проверьте формат и целостность файла.")
    static let tooLarge = ConversionError("Изображение слишком велико. Максимум 80 мегапикселей на страницу.")

    static func convert(_ job: Job, tools: Tools, scratch: URL, output: URL,
                        update: ProgressUpdate) async throws -> URL {
        if job.input == "pdf" {
            return try await readPDF(job, tools, scratch, output, update)
        }
        guard let input = CGImageSourceCreateWithURL(job.source as CFURL, nil),
              CGImageSourceGetCount(input) > 0 else { throw damaged }
        let count = CGImageSourceGetCount(input)
        let pdf = job.target == "pdf"
        let bundle = count > 1 && !pdf
        let result = try destination(bundle, scratch, output)
        let writer = pdf ? CGContext(output as CFURL, mediaBox: nil, nil) : nil
        if pdf && writer == nil { throw ConversionError("Не удалось создать PDF.") }
        defer { writer?.closePDF() }

        for index in 0..<count {
            try Task.checkCancellation()
            let image = try autoreleasepool { try frame(input, index) }
            if let writer {
                var rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
                writer.beginPage(mediaBox: &rect)
                writer.draw(image, in: rect)
                writer.endPage()
            } else {
                let url = page(result, bundle, index, job.target)
                try await save(image, job, tools, scratch, url)
            }
            update(Double(index + 1) / Double(count))
        }
        return result
    }

    private static func frame(_ input: CGImageSource, _ index: Int) throws -> CGImage {
        guard let data = CGImageSourceCopyPropertiesAtIndex(input, index, nil) as? [CFString: Any],
              let w = data[kCGImagePropertyPixelWidth] as? Int,
              let h = data[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { throw damaged }
        guard w <= 80_000_000 / h else { throw tooLarge }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(w, h)
        ]
        guard let frame = CGImageSourceCreateThumbnailAtIndex(input, index, options as CFDictionary) else { throw damaged }
        return frame
    }

    private static func destination(_ bundle: Bool, _ scratch: URL, _ out: URL) throws -> URL {
        if !bundle { return out }
        let pages = scratch.appendingPathComponent("pages", isDirectory: true)
        try FileManager.default.createDirectory(at: pages, withIntermediateDirectories: false)
        return pages
    }

    private static func page(_ base: URL, _ bundle: Bool, _ index: Int, _ ext: String) -> URL {
        bundle ? base.appendingPathComponent(String(format: "%04d.", index + 1) + ext) : base
    }

    private static func readPDF(_ job: Job, _ tools: Tools, _ scratch: URL, _ output: URL,
                                _ update: ProgressUpdate) async throws -> URL {
        guard let doc = PDFDocument(url: job.source), !doc.isLocked, doc.pageCount > 0 else {
            throw ConversionError("Невозможно открыть PDF. Проверьте файл и защиту паролем.")
        }
        guard doc.allowsCopying else { throw ConversionError("Владелец PDF ограничил копирование.") }
        if job.target == "txt" {
            guard let text = doc.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ConversionError("В PDF нет текстового слоя. Для сканов требуется распознавание текста.")
            }
            try text.write(to: output, atomically: true, encoding: .utf8)
            return output
        }
        let bundle = doc.pageCount > 1
        let result = try destination(bundle, scratch, output)
        for i in 0..<doc.pageCount {
            try Task.checkCancellation()
            let image = try autoreleasepool { () throws -> CGImage in
                guard let ref = doc.page(at: i)?.pageRef else { throw damaged }
                let rect = ref.getBoxRect(.cropBox)
                let rotated = ref.rotationAngle % 180 != 0
                let w = ceil((rotated ? rect.height : rect.width) * 2)
                let h = ceil((rotated ? rect.width : rect.height) * 2)
                guard w > 0, h > 0, w * h <= 80_000_000 else { throw tooLarge }
                let context = try background(Int(w), Int(h))
                let box = CGRect(x: 0, y: 0, width: w, height: h)
                context.concatenate(ref.getDrawingTransform(.cropBox, rect: box, rotate: 0, preserveAspectRatio: true))
                context.drawPDFPage(ref)
                guard let image = context.makeImage() else { throw damaged }
                return image
            }
            try await save(image, job, tools, scratch, page(result, bundle, i, job.target))
            update(Double(i + 1) / Double(doc.pageCount))
        }
        return result
    }

    private static func background(_ w: Int, _ h: Int) throws -> CGContext {
        guard let canvas = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw tooLarge }
        canvas.setFillColor(gray: 1, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return canvas
    }

    private static func save(_ image: CGImage, _ job: Job, _ tools: Tools,
                             _ scratch: URL, _ output: URL) async throws {
        let webp = job.target == "webp"
        let url = webp ? scratch.appendingPathComponent("frame.png") : output
        try autoreleasepool {
            guard let type = Formats.imageTypes[webp ? "png" : job.target],
                  let dest = CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil) else {
                throw ConversionError("Кодировщик для выбранного формата недоступен.")
            }
            var frame = image
            if ["jpg", "bmp"].contains(job.target) {
                let canvas = try background(image.width, image.height)
                canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                guard let flattened = canvas.makeImage() else { throw damaged }
                frame = flattened
            }
            let options = [kCGImageDestinationLossyCompressionQuality: Double(job.quality.percent) / 100]
            CGImageDestinationAddImage(dest, frame, options as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { throw ConversionError("Не удалось записать изображение.") }
        }
        if webp {
            guard let encoder = tools.webp else { throw ConversionError("Для WebP нужен cwebp.") }
            try await Command.run(encoder, ["-quiet", "-q", "\(job.quality.percent)", url.path, "-o", output.path],
                                  in: scratch, failure: "Не удалось создать WebP.")
        }
    }
}
