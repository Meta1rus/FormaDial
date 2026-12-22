import Foundation
import Darwin

public struct ConversionError: LocalizedError, Sendable {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

public enum Quality: String, CaseIterable, Sendable {
    case compact = "Компактно", balanced = "Баланс", high = "Высокое"
    var percent: Int {
        switch self { case .compact: 62; case .balanced: 84; case .high: 96 }
    }
}

public struct Job: Sendable {
    public let source: URL
    public let target: String
    public let directory: URL
    public let quality: Quality

    public init(_ source: URL, to target: String, in directory: URL? = nil, quality: Quality = .balanced) {
        self.source = source
        self.target = Formats.canonical(target)
        self.directory = directory ?? source.deletingLastPathComponent()
        self.quality = quality
    }

    var input: String { Formats.canonical(source.pathExtension) }

    // Staging on the destination volume makes the final exclusive rename atomic.
    func stage(_ work: (URL, URL) async throws -> URL) async throws -> URL {
        try Task.checkCancellation()
        let fm = FileManager.default
        guard (try source.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true else {
            throw ConversionError("Нужен обычный файл. Папки и пакеты не поддерживаются.")
        }
        let scratch = directory.appendingPathComponent(".formadial-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: scratch) }

        let output = scratch.appendingPathComponent("result").appendingPathExtension(target)
        let artifact = try await work(scratch, output)
        try Task.checkCancellation()
        let info = try artifact.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .fileSizeKey])
        let folder = info.isDirectory == true
        guard folder || (info.isRegularFile == true && (info.fileSize ?? 0) > 0) else {
            throw ConversionError("Преобразование не дало результата.")
        }

        var stem = source.deletingPathExtension().lastPathComponent
        while stem.utf8.count > 220 { stem.removeLast() }
        if folder { stem += " – " + target.uppercased() }
        for index in 1...10000 {
            let suffix = index == 1 ? "" : " (\(index))"
            let name = stem + suffix + (folder ? "" : "." + target)
            let destination = directory.appendingPathComponent(name, isDirectory: folder)
            if renamex_np(artifact.path, destination.path, UInt32(RENAME_EXCL)) == 0 { return destination }
            let code = errno
            if code != EEXIST { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO) }
        }
        throw ConversionError("Не удалось подобрать свободное имя в выбранной папке.")
    }
}

typealias ProgressUpdate = @Sendable (Double) -> Void

enum Command {
    static func run(_ tool: URL, _ args: [String], in scratch: URL, failure: String,
                    timeout: TimeInterval = 180, onTick: () -> Void = {}) async throws {
        try Task.checkCancellation()
        let task = Process()
        task.executableURL = tool
        task.arguments = args
        task.currentDirectoryURL = scratch
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try task.run()
        let start = ContinuousClock.now
        do {
            while task.isRunning {
                if start.duration(to: .now) > .seconds(timeout) {
                    throw ConversionError("Истекло время ожидания. Проверьте файл и повторите попытку.")
                }
                try await Task.sleep(for: .milliseconds(100))
                onTick()
            }
        } catch {
            if task.isRunning { task.terminate() }
            for _ in 0..<20 where task.isRunning {
                await Task.detached { try? await Task.sleep(for: .milliseconds(50)) }.value
            }
            if task.isRunning { kill(task.processIdentifier, SIGKILL) }
            task.waitUntilExit()
            throw error
        }
        try Task.checkCancellation()
        guard task.terminationStatus == 0 else { throw ConversionError(failure) }
    }
}
