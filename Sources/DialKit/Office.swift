import Foundation

enum Office {
    private static let exports = [
        "docx": "Office Open XML Text", "doc": "MS Word 97", "odt": "writer8",
        "txt": "Text (encoded):UTF8,LF", "rtf": "Rich Text Format", "md": "Markdown",
        "pptx": "Impress Office Open XML", "ppt": "MS PowerPoint 97", "odp": "impress8",
        "pps": "MS PowerPoint 97 AutoPlay", "ppsx": "Impress Office Open XML AutoPlay",
        "xlsx": "Calc Office Open XML", "xls": "MS Excel 97", "ods": "calc8",
        "csv": "Text - txt - csv (StarCalc):44,34,76,1,,0,false,true,true,false,false,0",
        "tsv": "Text - txt - csv (StarCalc):9,34,76,1,,0,false,true,true,false,false,0"
    ]

    private static func filter(_ job: Job) throws -> String {
        if let name = exports[job.target] { return name }
        if job.target == "pdf" {
            switch Formats.family(job.input) {
            case .document: return "writer_pdf_Export"
            case .slides: return "impress_pdf_Export"
            case .sheet: return "calc_pdf_Export"
            default: break
            }
        }
        throw ConversionError("Невозможно выбрать фильтр экспорта.")
    }

    private static func profile(in folder: URL) throws -> URL {
        let profile = folder.appendingPathComponent("profile", isDirectory: true)
        let user = profile.appendingPathComponent("user", isDirectory: true)
        try FileManager.default.createDirectory(at: user, withIntermediateDirectories: true)
        let config = """
        <?xml version="1.0" encoding="UTF-8"?>
        <oor:items xmlns:oor="http://openoffice.org/2001/registry">
        <item oor:path="/org.openoffice.Office.Common/Security/Scripting">
        <prop oor:name="DisableMacrosExecution" oor:op="fuse"><value>true</value></prop>
        <prop oor:name="MacroSecurityLevel" oor:op="fuse"><value>3</value></prop>
        <prop oor:name="BlockUntrustedRefererLinks" oor:op="fuse"><value>true</value></prop>
        </item>
        </oor:items>
        """
        try config.write(to: user.appendingPathComponent("registrymodifications.xcu"), atomically: true, encoding: .utf8)
        return profile
    }

    static func convert(_ job: Job, using program: URL, scratch: URL, output: URL) async throws -> URL {
        let profile = try profile(in: scratch)
        let inputFolder = scratch.appendingPathComponent("input", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: inputFolder, withIntermediateDirectories: false)
        // The helper sees a private copy, even for files with option-like names.
        let input = inputFolder.appendingPathComponent("result." + job.input)
        try fm.copyItem(at: job.source, to: input)
        var args = ["-env:UserInstallation=" + profile.absoluteString,
                    "--headless", "--norestore", "--nodefault", "--nofirststartwizard", "--nologo"]
        switch job.input {
        case "txt": args.append("--infilter=Text (encoded):UTF8,LF")
        case "md": args.append("--infilter=Markdown")
        case "csv", "tsv":
            let separator = job.input == "csv" ? 44 : 9
            args.append("--infilter=Text - txt - csv (StarCalc):\(separator),34,76,1,,0,false,false,false,false,false,0,false,false,false")
        default: break
        }
        let name = try filter(job)
        args += ["--convert-to", job.target + ":" + name, "--outdir", scratch.path, input.path]
        let failure = "LibreOffice не смог обработать файл. Проверьте его формат, версию и защиту паролем."
        try await Command.run(program, args, in: scratch, failure: failure, timeout: 600)
        guard fm.fileExists(atPath: output.path) else { throw ConversionError(failure) }
        return output
    }
}
