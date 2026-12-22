import Foundation

/// A snapshot remains valid when Finder changes the selection on mouse-up.
public struct QuickSelection: Sendable {
    public let files: [URL]
    public let choices: [String]
    private let counts: [String: Int]

    public static func anchored(at item: URL, selected: [URL]) -> [URL] {
        let anchor = item.standardizedFileURL
        guard selected.contains(where: { $0.standardizedFileURL == anchor }) else { return [anchor] }
        return selected
    }

    public init(_ urls: [URL], formats: Formats = Formats()) throws {
        var seen = Set<URL>()
        let unique = urls.map(\.standardizedFileURL).filter { seen.insert($0).inserted }
        guard !unique.isEmpty else { throw ConversionError("Сначала выделите файлы в Finder.") }
        var counts: [String: Int] = [:]
        var ordered: [String] = []
        var possible: Set<String>?
        for url in unique {
            let ext = Formats.canonical(url.pathExtension)
            guard url.isFileURL, !url.hasDirectoryPath, Formats.family(ext) != nil else {
                throw ConversionError("«\(url.lastPathComponent)» не поддерживается. Уберите этот объект из выделения.")
            }
            counts[ext, default: 0] += 1
            if counts[ext] != 1 { continue }
            let targets = formats.targets(for: ext)
            guard !targets.isEmpty else { throw ConversionError(formats.reason(for: ext)) }
            // An input already in the target format needs no new copy.
            let eligible = Set(targets + [ext])
            possible = possible.map { $0.intersection(eligible) } ?? eligible
            ordered += targets.filter { !ordered.contains($0) }
        }
        let choices = ordered.filter { possible?.contains($0) == true }
        guard !choices.isEmpty else {
            throw ConversionError("Нет общего формата для всех файлов. Измените выделение или задайте форматы отдельно в пакетной обработке.")
        }
        self.files = unique
        self.choices = choices
        self.counts = counts
    }

    public func alreadyIn(_ target: String) -> Int { counts[Formats.canonical(target)] ?? 0 }

    public func batch(to format: String) throws -> QuickBatch {
        let target = Formats.canonical(format)
        guard choices.contains(target) else { throw ConversionError("Этот формат подходит не для всех выбранных файлов.") }
        let jobs = files.filter { Formats.canonical($0.pathExtension) != target }.map { Job($0, to: target) }
        return QuickBatch(jobs: jobs, unchanged: alreadyIn(target))
    }
}

public struct QuickBatch: Sendable {
    public let jobs: [Job]
    public let unchanged: Int

    public struct Report: Sendable {
        public fileprivate(set) var outputs: [URL] = []
        public fileprivate(set) var errors: [String] = []
        public fileprivate(set) var cancelled = false
    }

    /// Keep peak memory bounded even for a large selection of movies or photos.
    public func run(started: (Int, Job) async -> Void,
                    convert: (Job) async throws -> URL) async -> Report {
        var report = Report()
        for (index, job) in jobs.enumerated() {
            do {
                try Task.checkCancellation()
                await started(index + 1, job)
                try Task.checkCancellation()
                report.outputs.append(try await convert(job))
            } catch is CancellationError {
                report.cancelled = true
                break
            } catch {
                report.errors.append(job.source.lastPathComponent + " — " + error.localizedDescription)
            }
        }
        return report
    }
}
