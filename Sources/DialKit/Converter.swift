import Foundation

public struct Converter: Sendable {
    public let formats: Formats

    public init(formats: Formats = Formats()) {
        self.formats = formats
    }

    public func convert(_ job: Job, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> URL {
        guard (try? License.read()) != nil else {
            throw ConversionError("Установите действующую лицензию FormaDial.")
        }
        return try await run(job, progress: progress)
    }

    func run(_ job: Job, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> URL {
        guard let family = Formats.family(job.input), formats.targets(for: job.input).contains(job.target) else {
            throw ConversionError("Это сочетание форматов недоступно.")
        }
        let tools = formats.tools
        let result = try await job.stage { scratch, output in
            switch family {
            case .image, .pdf:
                return try await Graphics.convert(job, tools: tools, scratch: scratch, output: output, update: progress)
            case .slides, .sheet, .document:
                guard let office = tools.office else { throw ConversionError(formats.reason(for: job.input)) }
                return try await Office.convert(job, using: office, scratch: scratch, output: output)
            case .audio, .video:
                return try await Media.convert(job, tools: tools, scratch: scratch, output: output, update: progress)
            }
        }
        progress(1)
        return result
    }
}
