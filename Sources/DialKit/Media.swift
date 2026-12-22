import Foundation
import AVFoundation

enum Media {
    private static let failure = "Проверьте кодек и целостность файла. Для извлечения звука нужна аудиодорожка."

    private static func options(_ job: Job) throws -> [String] {
        let q = job.quality
        let rate = q == .compact ? "96k" : q == .balanced ? "160k" : "256k"
        let crf = q == .compact ? "28" : q == .balanced ? "22" : "17"
        let sound = ["-map", "0:a:0", "-vn"]
        let movie = ["-map", "0:V:0", "-map", "0:a:0?", "-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2", "-pix_fmt", "yuv420p"]
        let aac = ["-c:a", "aac", "-b:a", rate]
        switch job.target {
        case "mp4", "mov", "m4v", "mkv":
            let extra = job.target == "mkv" ? [] : ["-movflags", "+faststart"]
            return movie + ["-c:v", "libx264", "-preset", "fast", "-crf", crf] + aac + extra
        case "avi":
            let scale = q == .compact ? "9" : q == .balanced ? "5" : "2"
            return movie + ["-c:v", "mpeg4", "-q:v", scale, "-c:a", "libmp3lame", "-b:a", rate]
        case "webm":
            let scale = q == .compact ? "39" : q == .balanced ? "32" : "24"
            return movie + ["-c:v", "libvpx-vp9", "-cpu-used", "4", "-crf", scale, "-b:v", "0",
                            "-c:a", "libopus", "-b:a", rate]
        case "m4a", "aac": return sound + aac
        case "mp3": return sound + ["-c:a", "libmp3lame", "-b:a", rate]
        case "ogg", "opus": return sound + ["-c:a", "libopus", "-b:a", rate]
        case "flac": return sound + ["-c:a", "flac"]
        case "wav", "caf": return sound + ["-c:a", "pcm_s16le"]
        case "aiff": return sound + ["-c:a", "pcm_s16be"]
        default: throw ConversionError(failure)
        }
    }

    static func convert(_ job: Job, tools: Tools, scratch: URL, output: URL,
                        update: ProgressUpdate) async throws -> URL {
        if let ffmpeg = tools.ffmpeg {
            let progress = scratch.appendingPathComponent("progress.txt")
            let duration = try? await AVURLAsset(url: job.source).load(.duration).seconds
            let args = ["-nostdin", "-hide_banner", "-loglevel", "error", "-n",
                        "-protocol_whitelist", "file", "-progress", progress.path, "-i", job.source.path,
                        "-map_metadata", "-1", "-map_chapters", "-1", "-sn", "-dn"]
            let settings = try options(job)
            try await Command.run(ffmpeg, args + settings + [output.path], in: scratch,
                                  failure: failure, timeout: 86_400) {
                guard let duration, duration.isFinite, duration > 0,
                      let file = try? FileHandle(forReadingFrom: progress) else { return }
                defer { try? file.close() }
                guard let end = try? file.seekToEnd() else { return }
                try? file.seek(toOffset: end > 2048 ? end - 2048 : 0)
                guard let data = try? file.read(upToCount: 2048),
                      let line = String(decoding: data, as: UTF8.self).split(separator: "\n")
                        .last(where: { $0.hasPrefix("out_time_us=") }),
                      let time = Double(line.dropFirst("out_time_us=".count)) else { return }
                update(min(0.99, max(0, time / 1_000_000 / duration)))
            }
        } else if Formats.family(job.input) == .video {
            var preset = job.quality == .compact ? "PresetLowQuality" : "PresetHighestQuality"
            if job.target == "m4a" { preset = "PresetAppleM4A" }
            let args = ["--source", job.source.path, "--preset", preset, "--output", output.path]
            try await Command.run(URL(fileURLWithPath: "/usr/bin/avconvert"), args, in: scratch,
                                  failure: failure, timeout: 86_400)
        } else {
            let codecs = ["wav": ["WAVE", "LEI16"], "aac": ["adts", "aac"], "m4a": ["m4af", "aac"],
                          "aiff": ["AIFF", "BEI16"], "flac": ["flac", "flac"], "caf": ["caff", "LEI16"]]
            guard let codec = codecs[job.target] else { throw ConversionError(failure) }
            let args = ["-f", codec[0], "-d", codec[1], job.source.path, output.path]
            try await Command.run(URL(fileURLWithPath: "/usr/bin/afconvert"), args, in: scratch,
                                  failure: failure, timeout: 86_400)
        }
        return output
    }
}
