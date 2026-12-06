import Foundation

// MARK: - Settings

enum FitMode: String, CaseIterable, Identifiable {
    case keep = "Keep shape"
    case crop = "Crop to fill"
    case stretch = "Stretch"
    var id: String { rawValue }
}

enum Quality: String, CaseIterable, Identifiable {
    case best = "Best"
    case balanced = "Balanced"
    case small = "Small file"
    var id: String { rawValue }
}

enum LoopMode: String, CaseIterable, Identifiable {
    case forever = "Forever"
    case once = "Play once"
    case count = "Set times"
    var id: String { rawValue }
}

struct GifSettings {
    var width: Int?
    var height: Int?
    var fit: FitMode = .keep
    var fps: Int = 15
    var start: Double?
    var end: Double?
    var quality: Quality = .best
    var maxBytes: Int64?
    var loop: LoopMode = .forever
    var loopCount: Int = 3
    var outputFolder: URL?
    var reveal: Bool = true
}

// MARK: - Tools

enum Tools {
    static func find(_ name: String) -> URL? {
        var places: [String] = []
        if let res = Bundle.main.resourceURL?.appendingPathComponent(name).path { places.append(res) }
        places += ["/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)", "/opt/local/bin/\(name)", "/usr/bin/\(name)"]
        for p in places where FileManager.default.isExecutableFile(atPath: p) {
            return URL(fileURLWithPath: p)
        }
        return nil
    }
    static var ffmpeg: URL? { find("ffmpeg") }
    static var ffprobe: URL? { find("ffprobe") }
}

// MARK: - Helpers

func parseTime(_ text: String) -> Double?? {
    // nil  -> invalid,  .some(nil) -> empty (not set),  .some(x) -> seconds
    let t = text.trimmingCharacters(in: .whitespaces)
    if t.isEmpty { return .some(nil) }
    let parts = t.split(separator: ":", omittingEmptySubsequences: false)
    if parts.count > 3 { return nil }
    var total = 0.0
    for p in parts {
        guard let v = Double(p.replacingOccurrences(of: ",", with: ".")), v >= 0 else { return nil }
        total = total * 60 + v
    }
    return .some(total)
}

func formatTime(_ s: Double) -> String {
    let total = max(0, s)
    let m = Int(total) / 60
    let sec = total - Double(m * 60)
    if sec.truncatingRemainder(dividingBy: 1) < 0.05 {
        return String(format: "%d:%02d", m, Int(sec))
    }
    return String(format: "%d:%04.1f", m, sec)
}

func formatBytes(_ b: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
}

func uniqueURL(folder: URL, base: String, ext: String) -> URL {
    var url = folder.appendingPathComponent(base).appendingPathExtension(ext)
    var n = 2
    while FileManager.default.fileExists(atPath: url.path) {
        url = folder.appendingPathComponent("\(base) \(n)").appendingPathExtension(ext)
        n += 1
    }
    return url
}

// MARK: - Filter building

enum GifBuilder {
    static func filter(_ s: GifSettings, fps: Int, shrink: Double) -> String {
        var chain = ["fps=\(fps)"]
        let f = ":flags=lanczos"
        switch (s.width, s.height) {
        case let (w?, h?):
            switch s.fit {
            case .keep:
                chain.append("scale=\(w):\(h):force_original_aspect_ratio=decrease\(f)")
            case .crop:
                chain.append("scale=\(w):\(h):force_original_aspect_ratio=increase\(f)")
                chain.append("crop=\(w):\(h)")
            case .stretch:
                chain.append("scale=\(w):\(h)\(f)")
            }
        case let (w?, nil):
            chain.append("scale=\(w):-1\(f)")
        case let (nil, h?):
            chain.append("scale=-1:\(h)\(f)")
        default:
            break
        }
        if shrink < 0.999 {
            chain.append("scale=trunc(iw*\(String(format: "%.3f", shrink))/2)*2:-1\(f)")
        }
        chain.append("setsar=1")

        let gen: String
        let use: String
        switch s.quality {
        case .best:
            gen = "palettegen=max_colors=256:stats_mode=diff"
            use = "paletteuse=dither=sierra2_4a:diff_mode=rectangle"
        case .balanced:
            gen = "palettegen=max_colors=192:stats_mode=diff"
            use = "paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle"
        case .small:
            gen = "palettegen=max_colors=96:stats_mode=diff"
            use = "paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle"
        }
        return "[0:v]\(chain.joined(separator: ",")),split[a][b];[a]\(gen)[p];[b][p]\(use)"
    }

    static func loopValue(_ s: GifSettings) -> String {
        switch s.loop {
        case .forever: return "0"
        case .once: return "-1"
        case .count: return String(max(1, s.loopCount - 1))
        }
    }

    static func args(input: URL, output: URL, s: GifSettings, fps: Int, shrink: Double) -> [String] {
        var a = ["-hide_banner", "-loglevel", "error", "-nostats", "-progress", "pipe:1", "-y"]
        if let st = s.start, st > 0 { a += ["-ss", String(format: "%.3f", st)] }
        a += ["-i", input.path]
        if let e = s.end { a += ["-t", String(format: "%.3f", e - (s.start ?? 0))] }
        a += ["-filter_complex", filter(s, fps: fps, shrink: shrink),
              "-loop", loopValue(s), "-an", "-f", "gif", output.path]
        return a
    }
}

// MARK: - Process runner

final class Runner: @unchecked Sendable {
    private let process = Process()
    private let lock = NSLock()
    private var partial = ""
    private var allOut = ""
    private var allErr = ""

    func run(_ exe: URL, _ args: [String], onLine: (@Sendable (String) -> Void)? = nil) async -> (code: Int32, out: String, err: String) {
        process.executableURL = exe
        process.arguments = args
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice

        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard let self, !d.isEmpty else { return }
            self.take(String(decoding: d, as: UTF8.self), onLine: onLine)
        }
        err.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard let self, !d.isEmpty else { return }
            self.lock.lock()
            self.allErr += String(decoding: d, as: UTF8.self)
            if self.allErr.count > 20000 { self.allErr = String(self.allErr.suffix(8000)) }
            self.lock.unlock()
        }

        return await withCheckedContinuation { cont in
            process.terminationHandler = { [weak self] p in
                out.fileHandleForReading.readabilityHandler = nil
                err.fileHandleForReading.readabilityHandler = nil
                let restOut = out.fileHandleForReading.readDataToEndOfFile()
                let restErr = err.fileHandleForReading.readDataToEndOfFile()
                guard let self else { cont.resume(returning: (p.terminationStatus, "", "")); return }
                if !restOut.isEmpty { self.take(String(decoding: restOut, as: UTF8.self), onLine: onLine) }
                self.lock.lock()
                self.allErr += String(decoding: restErr, as: UTF8.self)
                let o = self.allOut, e = self.allErr
                self.lock.unlock()
                cont.resume(returning: (p.terminationStatus, o, e))
            }
            do { try process.run() } catch {
                process.terminationHandler = nil
                cont.resume(returning: (-1, "", error.localizedDescription))
            }
        }
    }

    private func take(_ s: String, onLine: (@Sendable (String) -> Void)?) {
        lock.lock()
        allOut += s
        if allOut.count > 200_000 { allOut = String(allOut.suffix(100_000)) }
        partial += s
        var lines = partial.components(separatedBy: "\n")
        partial = lines.removeLast()
        lock.unlock()
        if let onLine { lines.forEach(onLine) }
    }

    func stop() {
        if process.isRunning { process.terminate() }
    }
}

// MARK: - Probe

struct VideoInfo {
    var duration: Double?
    var width: Int?
    var height: Int?
}

func probe(_ url: URL) async -> VideoInfo? {
    guard let fp = Tools.ffprobe else { return nil }
    let r = await Runner().run(fp, ["-v", "error", "-select_streams", "v:0",
                                    "-show_entries", "stream=width,height:format=duration",
                                    "-of", "json", url.path])
    guard r.code == 0, let data = r.out.data(using: .utf8),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    var info = VideoInfo()
    if let streams = obj["streams"] as? [[String: Any]], let s = streams.first {
        info.width = s["width"] as? Int
        info.height = s["height"] as? Int
    }
    if let fmt = obj["format"] as? [String: Any], let d = fmt["duration"] as? String {
        info.duration = Double(d)
    }
    if info.width == nil { return nil }
    return info
}

func friendlyError(_ err: String) -> String {
    let lines = err.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    guard let last = lines.last else { return "Something went wrong." }
    if last.localizedCaseInsensitiveContains("Invalid data found") { return "This file is not a video I can read." }
    if last.localizedCaseInsensitiveContains("Permission denied") || last.localizedCaseInsensitiveContains("Operation not permitted") {
        return "No permission to save there. Pick another Save folder."
    }
    return String(last.prefix(160))
}
