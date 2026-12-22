import Foundation
import AVFoundation
import Testing
@testable import DialKit

struct MediaTests {
    @Test(.enabled(if: Tools.detect().ffmpeg != nil))
    func transcodeAndExtract() async throws {
        let ffmpeg = try #require(Tools.detect().ffmpeg)
        let converter = Converter()
        try await withFolder { folder in
            let input = folder.appendingPathComponent("Видеотест.mov")
            try await Command.run(ffmpeg, ["-f", "lavfi", "-i", "testsrc2=size=128x96:rate=12",
                                           "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=44100",
                                           "-t", "1", "-c:v", "libx264", "-c:a", "aac", input.path],
                                  in: folder, failure: "Не удалось создать видео")
            var movie = input
            for ext in ["mp4", "webm", "avi", "mkv", "m4v", "mov"] {
                movie = try await converter.run(Job(movie, to: ext))
                try await Command.run(ffmpeg, ["-xerror", "-i", movie.path, "-map", "0:v:0", "-map", "0:a:0",
                                               "-f", "null", "-"], in: folder, failure: "Проверка дорожек \(ext)")
            }
            var music = try await converter.run(Job(movie, to: "m4a"))
            for ext in ["mp3", "flac", "caf", "wav", "aac", "ogg", "opus", "aiff"] {
                music = try await converter.run(Job(music, to: ext))
                try await Command.run(ffmpeg, ["-xerror", "-i", music.path, "-map", "0:a:0", "-f", "null", "-"],
                                      in: folder, failure: "Проверка аудио \(ext)")
            }
            let native = Converter(formats: Formats(Tools()))
            let nativeWAV = try await native.run(Job(music, to: "wav"))
            let file = try AVAudioFile(forReading: nativeWAV)
            #expect(file.length > 10_000)
            let nativeVideo = try await native.run(Job(input, to: "mp4"))
            let duration = try await AVURLAsset(url: nativeVideo).load(.duration)
            #expect(duration.seconds > 0.8)
        }
    }

    @Test func rejectionAndCancellation() async throws {
        try await withFolder { folder in
            let input = try picture(in: folder)
            await #expect(throws: ConversionError.self) {
                _ = try await Converter().run(Job(input, to: "docx"))
            }
            let process = Task {
                try await Job(input, to: "jpg").stage { scratch, output in
                    try await Command.run(URL(fileURLWithPath: "/bin/sleep"), ["10"], in: scratch, failure: "sleep")
                    return output
                }
            }
            try await Task.sleep(for: .milliseconds(200))
            process.cancel()
            await #expect(throws: CancellationError.self) { _ = try await process.value }
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 1)
        }
    }
}
