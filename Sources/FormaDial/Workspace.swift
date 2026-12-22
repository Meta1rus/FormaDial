import AppKit
import SwiftUI
import UniformTypeIdentifiers
import DialKit

enum Panel: String, Identifiable {
    case license, guide
    var id: String { rawValue }
}

struct QueueEntry: Identifiable {
    enum Status: Equatable {
        case ready, working, complete(URL), failed(String)
    }

    let id = UUID()
    let source: URL
    let size: Int64
    let family: Family
    let choices: [String]
    var target: String
    var quality: Quality
    var status = Status.ready

    var result: URL? {
        if case let .complete(url) = status { return url }
        return nil
    }
}

private struct Imported {
    var files: [(URL, Int64, Family, [String])] = []
    var failures: [String] = []

    init(_ urls: [URL], formats: Formats) {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isPackageKey, .fileSizeKey, .isSymbolicLinkKey]
        func inspect(_ url: URL, nested: Bool) {
            do {
                let info = try url.resourceValues(forKeys: keys)
                guard info.isSymbolicLink != true else {
                    if !nested { failures.append(url.lastPathComponent + " — выберите оригинал вместо ссылки.") }
                    return
                }
                if !nested, info.isDirectory == true && info.isPackage != true {
                    guard let list = fm.enumerator(at: url, includingPropertiesForKeys: Array(keys),
                                                   options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
                        failures.append("Не удалось прочитать папку " + url.lastPathComponent)
                        return
                    }
                    for case let file as URL in list { inspect(file, nested: true) }
                    return
                }
                let ext = url.pathExtension
                let targets = formats.targets(for: ext)
                guard let family = Formats.family(ext), !targets.isEmpty else {
                    if !nested || Formats.family(ext) != nil {
                        failures.append(url.lastPathComponent + " — " + formats.reason(for: ext))
                    }
                    return
                }
                guard info.isRegularFile == true else {
                    failures.append(url.lastPathComponent + " — сохраните пакет как одиночный файл.")
                    return
                }
                files.append((url.standardizedFileURL, Int64(info.fileSize ?? 0), family, targets))
            } catch {
                failures.append(url.lastPathComponent + " — " + error.localizedDescription)
            }
        }
        for url in urls where url.isFileURL { inspect(url, nested: false) }
    }
}

@MainActor
final class Workspace: ObservableObject {
    @Published var entries: [QueueEntry] = []
    @Published var selected: UUID?
    @Published var example: Family = .image
    @Published var previewTarget: [Family: String] = [:]
    @Published var previewQuality: Quality = .balanced
    @Published var directory: URL?
    @Published var scan = false
    @Published var busy = false
    @Published var stopping = false
    @Published var progress: Double = 0
    @Published var current: UUID?
    @Published var counter = ""
    @Published var panel: Panel?
    @Published var message: String?
    @Published var license = try? License.read()
    @Published var formats = Formats()
    private var operation: Task<Void, Never>?
    private let folderKey = "exportDirectory"

    init() {
        if let location = UserDefaults.standard.url(forKey: folderKey) { directory = location }
    }

    var locked: Bool { busy || scan }
    var index: Int? { entries.firstIndex { $0.id == selected } }
    var entry: QueueEntry? { index.map { entries[$0] } }
    var family: Family { entry?.family ?? example }
    var choices: [String] { entry?.choices ?? formats.outputs(for: family) }
    var target: String {
        if let entry { return entry.target }
        if let preferred = previewTarget[family], choices.contains(preferred) { return preferred }
        return choices.first ?? ""
    }
    var quality: Quality { entry?.quality ?? previewQuality }
    var pending: Int { entries.filter { $0.result == nil }.count }
    var completed: [URL] { entries.compactMap(\.result) }
    var readyToReveal: Bool { !entries.isEmpty && pending == 0 }
    var hasQuality: Bool {
        guard family == .image || family == .pdf || formats.tools.ffmpeg != nil else { return false }
        return ["jpg", "heic", "webp", "avif", "mp4", "m4v", "mov", "mkv", "webm", "avi",
                "m4a", "aac", "mp3", "ogg", "opus"].contains(target)
    }
    var compatible: Int {
        let format = target
        let selectedQuality = quality
        return entries.filter { $0.id != selected && $0.choices.contains(format) && $0.result == nil &&
            ($0.target != format || $0.quality != selectedQuality) }.count
    }

    func choose(_ format: String, quality newQuality: Quality? = nil) {
        guard !locked, choices.contains(format) else { return }
        let value = newQuality ?? quality
        if let i = index {
            guard entries[i].target != format || entries[i].quality != value else { return }
            entries[i].target = format
            entries[i].quality = value
            entries[i].status = .ready
        } else {
            previewTarget[family] = format
            previewQuality = value
        }
    }

    func step(_ delta: Int) {
        let list = choices
        if let i = list.firstIndex(of: target) { choose(list[(i + delta + list.count) % list.count]) }
    }

    func applyToOthers() {
        guard !locked else { return }
        let format = target, value = quality
        for i in entries.indices where entries[i].id != selected && entries[i].result == nil && entries[i].choices.contains(format) {
            entries[i].target = format
            entries[i].quality = value
            entries[i].status = .ready
        }
    }

    func openFiles(folders: Bool = false) {
        guard !locked else { return }
        let picker = NSOpenPanel()
        picker.canChooseFiles = !folders
        picker.canChooseDirectories = folders
        picker.allowsMultipleSelection = true
        picker.prompt = "Добавить"
        if picker.runModal() == .OK { add(picker.urls) }
    }

    func outputFolder(reset: Bool = false) {
        guard !locked else { return }
        if reset {
            directory = nil
            UserDefaults.standard.removeObject(forKey: folderKey)
            return
        }
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = true
        picker.directoryURL = directory
        picker.prompt = "Сохранять сюда"
        if picker.runModal() == .OK, let url = picker.url {
            directory = url
            UserDefaults.standard.set(url, forKey: folderKey)
        }
    }

    func add(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard !locked else { message = "Дождитесь окончания текущей операции и добавьте файлы ещё раз."; return }
        if urls.count == 1, urls[0].pathExtension.lowercased() == "fdlicense" {
            panel = .license
            return
        }
        scan = true
        let formats = formats
        Task {
            let input = await Task.detached(priority: .userInitiated) { Imported(urls, formats: formats) }.value
            var known = Set(entries.map(\.source))
            var new: [QueueEntry] = []
            for (url, size, group, targets) in input.files where known.insert(url).inserted {
                let preferred = previewTarget[group] ?? ""
                let format = targets.contains(preferred) ? preferred : targets[0]
                new.append(QueueEntry(source: url, size: size, family: group, choices: targets,
                                      target: format, quality: previewQuality))
            }
            entries += new
            if let first = new.first { selected = first.id }
            scan = false
            if !input.failures.isEmpty {
                message = input.failures.prefix(4).joined(separator: "\n") +
                    (input.failures.count > 4 ? "\nЕщё пропущено файлов — \(input.failures.count - 4)" : "")
            } else if new.isEmpty {
                message = input.files.isEmpty ? "В папке нет поддерживаемых файлов." : "Эти файлы уже в очереди."
            }
        }
    }

    func remove(_ id: UUID? = nil) {
        guard !locked else { return }
        if let id, let i = entries.firstIndex(where: { $0.id == id }) {
            entries.remove(at: i)
            if selected == id { selected = entries.isEmpty ? nil : entries[min(i, entries.count - 1)].id }
        } else if id == nil {
            entries.removeAll()
            selected = nil
        }
    }

    func activate() {
        let picker = NSOpenPanel()
        picker.prompt = "Активировать"
        picker.allowedContentTypes = [UTType(filenameExtension: "fdlicense") ?? .data]
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do {
            license = try License.read(from: url, install: true)
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }

    func start() {
        guard !locked, !entries.isEmpty else { return }
        if readyToReveal { NSWorkspace.shared.activateFileViewerSelecting(completed); return }
        license = try? License.read()
        guard license != nil else { panel = .license; return }
        if let directory, !FileManager.default.isWritableFile(atPath: directory.path) {
            message = "Нет доступа к папке сохранения. Выберите другую папку."
            return
        }
        let converter = Converter(formats: formats)
        let indices = entries.indices.filter { entries[$0].result == nil }
        busy = true
        operation = Task { [self] in
            defer { current = nil; busy = false; stopping = false; operation = nil }
            for (number, i) in indices.enumerated() {
                if Task.isCancelled { break }
                let item = entries[i]
                let job = Job(item.source, to: item.target, in: directory, quality: item.quality)
                progress = 0
                counter = "\(number + 1) из \(indices.count)"
                current = item.id
                entries[i].status = .working
                do {
                    let result = try await converter.convert(job) { [weak self] value in
                        Task { @MainActor [weak self] in
                            if self?.current == item.id { self?.progress = value }
                        }
                    }
                    entries[i].status = .complete(result)
                } catch is CancellationError {
                    entries[i].status = .ready
                    break
                } catch {
                    entries[i].status = .failed(error.localizedDescription)
                }
            }
        }
    }

    func cancel() {
        guard busy else { return }
        stopping = true
        operation?.cancel()
    }
}
