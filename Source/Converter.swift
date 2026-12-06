import AppKit
import UniformTypeIdentifiers

enum JobStatus: Equatable {
    case waiting
    case working(Double, String)
    case done(URL, Int64, String?)
    case failed(String)
    case stopped
}

struct Job: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    var info: VideoInfo?
    var probed = false
    var status: JobStatus = .waiting

    static func == (a: Job, b: Job) -> Bool {
        a.id == b.id && a.status == b.status && a.probed == b.probed
    }
}

@MainActor
final class Converter: ObservableObject {
    static let shared = Converter()

    @Published var jobs: [Job] = []
    @Published var isRunning = false
    @Published var alert: String?

    private var runner: Runner?
    private var stopRequested = false

    static let videoExtensions: Set<String> = [
        "mp4", "m4v", "mov", "qt", "webm", "avi", "mkv", "wmv", "flv", "mpg", "mpeg",
        "3gp", "3g2", "ts", "mts", "m2ts", "ogv", "vob", "mxf", "gif", "f4v", "asf", "dv"
    ]

    var pendingCount: Int {
        jobs.filter { if case .done = $0.status { return false }; return true }.count
    }

    // MARK: Adding files

    func add(_ urls: [URL]) {
        var found: [URL] = []
        let fm = FileManager.default
        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                if let e = fm.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                    for case let f as URL in e where Self.videoExtensions.contains(f.pathExtension.lowercased()) {
                        found.append(f)
                    }
                }
            } else {
                found.append(url)
            }
        }
        let existing = Set(jobs.map { $0.url.standardizedFileURL })
        for url in found where !existing.contains(url.standardizedFileURL) {
            let job = Job(url: url)
            jobs.append(job)
            let id = job.id
            Task {
                let info = await probe(url)
                self.update(id) {
                    $0.info = info
                    $0.probed = true
                    if info == nil, case .waiting = $0.status {
                        $0.status = .failed("This file is not a video I can read.")
                    }
                }
            }
        }
    }

    func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        var types: [UTType] = [.movie, .video, .mpeg4Movie, .quickTimeMovie, .avi, .gif]
        types += Self.videoExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowedContentTypes = types
        panel.prompt = "Add"
        panel.message = "Choose videos (or a folder of videos) to turn into GIFs"
        if panel.runModal() == .OK { add(panel.urls) }
    }

    func remove(_ id: UUID) {
        if let j = jobs.first(where: { $0.id == id }), case .working = j.status { return }
        jobs.removeAll { $0.id == id }
    }

    func clearFinished() {
        jobs.removeAll {
            switch $0.status {
            case .done, .failed, .stopped: return true
            default: return false
            }
        }
    }

    func clearAll() {
        guard !isRunning else { return }
        jobs.removeAll()
    }

    func redo(_ id: UUID) {
        update(id) { $0.status = .waiting }
    }

    private func update(_ id: UUID, _ change: (inout Job) -> Void) {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        change(&jobs[i])
    }

    // MARK: Converting

    func stop() {
        stopRequested = true
        runner?.stop()
    }

    func convertAll(_ s: GifSettings) {
        guard !isRunning else { return }
        guard let ff = Tools.ffmpeg else {
            alert = "I can't find FFmpeg on this Mac. It's the free tool that makes the GIFs. Install it with Homebrew: brew install ffmpeg"
            return
        }
        if let st = s.start, let e = s.end, e <= st {
            alert = "The end time must be after the start time."
            return
        }
        if let folder = s.outputFolder, !FileManager.default.fileExists(atPath: folder.path) {
            alert = "The save folder doesn't exist anymore. Please pick it again."
            return
        }
        // Reset failed/stopped so they run again
        for i in jobs.indices {
            switch jobs[i].status {
            case .failed, .stopped:
                if jobs[i].info != nil || !jobs[i].probed { jobs[i].status = .waiting }
            default: break
            }
        }
        let ids = jobs.filter { $0.status == .waiting }.map(\.id)
        guard !ids.isEmpty else { return }
        isRunning = true
        stopRequested = false
        Task {
            var made: [URL] = []
            for id in ids {
                if stopRequested { break }
                if let url = await convert(id, s, ff) { made.append(url) }
            }
            if stopRequested {
                for i in jobs.indices where jobs[i].status == .waiting { jobs[i].status = .stopped }
            }
            isRunning = false
            runner = nil
            if s.reveal && !made.isEmpty {
                NSWorkspace.shared.activateFileViewerSelecting(made)
            }
        }
    }

    private func convert(_ id: UUID, _ s: GifSettings, _ ff: URL) async -> URL? {
        guard var job = jobs.first(where: { $0.id == id }) else { return nil }
        if !job.probed {
            job.info = await probe(job.url)
            update(id) { $0.info = job.info; $0.probed = true }
        }
        guard let info = job.info else {
            update(id) { $0.status = .failed("This file is not a video I can read.") }
            return nil
        }
        let start = s.start ?? 0
        if let d = info.duration, start >= d {
            update(id) { $0.status = .failed("Start time is after the video ends (\(formatTime(d))).") }
            return nil
        }
        var length = info.duration.map { $0 - start } ?? 0
        if let e = s.end { length = min(length > 0 ? length : .infinity, e - start) }

        let folder = s.outputFolder ?? job.url.deletingLastPathComponent()
        let out = uniqueURL(folder: folder, base: job.url.deletingPathExtension().lastPathComponent, ext: "gif")

        let shrinkSteps: [Double] = s.maxBytes == nil ? [1.0] : [1.0, 0.85, 0.7, 0.58, 0.47, 0.38]
        var note: String? = nil

        for (n, shrink) in shrinkSteps.enumerated() {
            if stopRequested { break }
            let fps = n == 0 ? s.fps : max(8, s.fps - 2 * n)
            let label = n == 0 ? "Making GIF" : "Making it smaller (try \(n + 1))"
            update(id) { $0.status = .working(0, label) }

            let r = Runner()
            runner = r
            let total = length
            let result = await r.run(ff, GifBuilder.args(input: job.url, output: out, s: s, fps: fps, shrink: shrink)) { line in
                guard total > 0, line.hasPrefix("out_time_us=") || line.hasPrefix("out_time_ms="),
                      let v = Double(line.split(separator: "=").last ?? "") else { return }
                let p = min(1, max(0, v / 1_000_000 / total))
                Task { @MainActor in
                    Converter.shared.update(id) {
                        if case .working(_, let l) = $0.status { $0.status = .working(p, l) }
                    }
                }
            }
            if stopRequested {
                try? FileManager.default.removeItem(at: out)
                update(id) { $0.status = .stopped }
                return nil
            }
            if result.code != 0 {
                try? FileManager.default.removeItem(at: out)
                update(id) { $0.status = .failed(friendlyError(result.err)) }
                return nil
            }
            let size = (try? FileManager.default.attributesOfItem(atPath: out.path)[.size] as? Int64) ?? 0
            if let max = s.maxBytes, size > max {
                if n == shrinkSteps.count - 1 {
                    note = "Still over your size limit. Try a shorter clip or smaller width."
                } else {
                    continue
                }
            } else if n > 0 {
                note = "Made smaller to fit your size limit."
            }
            update(id) { $0.status = .done(out, size, note) }
            return out
        }
        try? FileManager.default.removeItem(at: out)
        update(id) { $0.status = .stopped }
        return nil
    }
}
