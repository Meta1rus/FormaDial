import Foundation
import ImageIO

public enum Family: String, CaseIterable, Identifiable, Sendable {
    case image = "Фото", document = "Текст", slides = "Презентации"
    case sheet = "Таблицы", video = "Видео", audio = "Аудио", pdf = "PDF"

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .image: "photo"
        case .document: "doc.text"
        case .slides: "rectangle.on.rectangle.angled"
        case .sheet: "tablecells"
        case .video: "film"
        case .audio: "waveform"
        case .pdf: "doc.richtext"
        }
    }

    var base: [String] {
        switch self {
        case .image: ["png", "jpg", "heic", "avif", "tiff", "bmp", "gif"]
        case .document: ["docx", "odt", "rtf", "txt", "doc", "md"]
        case .slides: ["pptx", "odp", "ppt", "ppsx", "pps"]
        case .sheet: ["xlsx", "ods", "xls", "csv", "tsv"]
        case .video: ["mp4", "mov", "m4v"]
        case .audio: ["m4a", "wav", "flac", "aiff", "caf", "aac"]
        case .pdf: ["pdf"]
        }
    }
}

public struct Tools: Sendable {
    public var office: URL?
    public var ffmpeg: URL?
    public var webp: URL?
    public var imageTypes: Set<String>

    public init(office: URL? = nil, ffmpeg: URL? = nil, webp: URL? = nil,
                imageTypes: Set<String> = Set(CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])) {
        self.office = office
        self.ffmpeg = ffmpeg
        self.webp = webp
        self.imageTypes = imageTypes
    }

    public static func detect() -> Tools {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        func find(_ paths: [String]) -> URL? {
            paths.first(where: FileManager.default.isExecutableFile(atPath:)).map { URL(fileURLWithPath: $0) }
        }
        let bins = ["/opt/homebrew/bin", "/usr/local/bin", home + "/Library/Application Support/FormaDial/bin"]
        return Tools(
            office: find(["/Applications", home + "/Applications"].map { $0 + "/LibreOffice.app/Contents/MacOS/soffice" }),
            ffmpeg: find(bins.map { $0 + "/ffmpeg" }),
            webp: find(bins.map { $0 + "/cwebp" })
        )
    }
}

public struct Formats: Sendable {
    public let tools: Tools
    public init(_ tools: Tools = .detect()) { self.tools = tools }

    public static let imageTypes = [
        "png": "public.png", "jpg": "public.jpeg", "heic": "public.heic", "avif": "public.avif",
        "tiff": "public.tiff", "bmp": "com.microsoft.bmp", "gif": "com.compuserve.gif"
    ]
    private static let moreVideo = ["mkv", "webm", "avi", "mpg", "wmv", "flv", "mts", "m2ts", "3gp"]
    private static let moreAudio = ["ogg", "opus", "wma"]

    public static func canonical(_ ext: String) -> String {
        let ext = ext.lowercased()
        return ["jpeg": "jpg", "jpe": "jpg", "heif": "heic", "tif": "tiff",
                "aif": "aiff", "mpeg": "mpg", "markdown": "md"][ext] ?? ext
    }

    public static func family(_ ext: String) -> Family? {
        let ext = canonical(ext)
        if ["webp", "jp2", "jxl"].contains(ext) { return .image }
        if ["key", "pptm", "potx", "otp", "fodp"].contains(ext) { return .slides }
        if ["pages", "docm", "fodt"].contains(ext) { return .document }
        if ["numbers", "xlsm", "fods"].contains(ext) { return .sheet }
        if moreVideo.contains(ext) { return .video }
        if moreAudio.contains(ext) || ext == "mp3" { return .audio }
        return Family.allCases.first { $0.base.contains(ext) }
    }

    public func outputs(for family: Family) -> [String] {
        let base = family.base
        switch family {
        case .image:
            var result = base.filter { tools.imageTypes.contains(Self.imageTypes[$0] ?? "") }
            if tools.webp != nil { result.insert("webp", at: min(result.count, 2)) }
            return result + ["pdf"]
        case .document, .slides, .sheet:
            return tools.office == nil ? [] : base + ["pdf"]
        case .video:
            return base + (tools.ffmpeg == nil ? [] : ["mkv", "webm", "avi"]) + ["m4a"]
        case .audio:
            return (tools.ffmpeg == nil ? [] : ["mp3", "ogg", "opus"]) + base
        case .pdf:
            return ["txt", "png", "jpg", "tiff"]
        }
    }

    public func targets(for input: String) -> [String] {
        let ext = Self.canonical(input)
        guard let family = Self.family(ext) else { return [] }
        if tools.ffmpeg == nil && (Self.moreVideo + Self.moreAudio).contains(ext) { return [] }
        return outputs(for: family).filter { $0 != ext }
    }

    public func reason(for input: String) -> String {
        switch Self.family(input) {
        case .slides, .document, .sheet: "Для офисных файлов нужен LibreOffice в папке «Программы»."
        case .video, .audio: "Для этого формата нужен FFmpeg."
        default: "Формат файла не поддерживается."
        }
    }
}
