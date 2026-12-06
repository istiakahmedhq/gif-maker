import SwiftUI
import AppKit
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in Converter.shared.add(urls) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            Updater.shared.check(userAsked: false)
        }
    }
}

@main
struct GifMakerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var conv = Converter.shared

    var body: some Scene {
        Window("GIF Maker", id: "main") {
            ContentView()
                .environmentObject(conv)
                .frame(minWidth: 900, minHeight: 600)
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { Updater.shared.check(userAsked: true) }
            }
            CommandGroup(replacing: .newItem) {
                Button("Add Videos…") { conv.pickFiles() }
                    .keyboardShortcut("o")
            }
        }
    }
}

// MARK: - Main view

struct ContentView: View {
    @EnvironmentObject var conv: Converter

    @AppStorage("width") private var width = "640"
    @AppStorage("height") private var height = ""
    @AppStorage("fit") private var fit = FitMode.keep
    @AppStorage("fps") private var fps = 15
    @AppStorage("start") private var start = ""
    @AppStorage("end") private var end = ""
    @AppStorage("quality") private var quality = Quality.best
    @AppStorage("limitSize") private var limitSize = false
    @AppStorage("maxMB") private var maxMB = 5.0
    @AppStorage("loop") private var loop = LoopMode.forever
    @AppStorage("loopCount") private var loopCount = 3
    @AppStorage("outputPath") private var outputPath = ""
    @AppStorage("reveal") private var reveal = true

    @State private var dropOn = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                filesArea
                Divider()
                SettingsPanel(width: $width, height: $height, fit: $fit, fps: $fps,
                              start: $start, end: $end, quality: $quality,
                              limitSize: $limitSize, maxMB: $maxMB,
                              loop: $loop, loopCount: $loopCount, reveal: $reveal)
                    .frame(width: 320)
            }
            Divider()
            bottomBar
        }
        .alert("Heads up", isPresented: Binding(get: { conv.alert != nil }, set: { if !$0 { conv.alert = nil } })) {
            Button("OK") { conv.alert = nil }
        } message: {
            Text(conv.alert ?? "")
        }
    }

    // MARK: Files

    private var filesArea: some View {
        ZStack {
            if conv.jobs.isEmpty {
                emptyDrop
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Text("\(conv.jobs.count) video\(conv.jobs.count == 1 ? "" : "s")")
                            .font(.headline)
                        Spacer()
                        Button { conv.pickFiles() } label: { Label("Add more", systemImage: "plus") }
                        Button("Clear finished") { conv.clearFinished() }
                            .disabled(conv.isRunning)
                        Button("Clear all") { conv.clearAll() }
                            .disabled(conv.isRunning)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    Divider()
                    List {
                        ForEach(conv.jobs) { job in
                            JobRow(job: job)
                                .padding(.vertical, 4)
                        }
                    }
                    .listStyle(.inset)
                }
            }
            if dropOn {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.accentColor.opacity(0.08)))
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onDrop(of: [.fileURL], isTargeted: $dropOn) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { Task { @MainActor in Converter.shared.add([url]) } }
                }
            }
            return true
        }
    }

    private var emptyDrop: some View {
        VStack(spacing: 16) {
            Image(systemName: "film.stack")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.secondary)
            Text("Drop videos here")
                .font(.title2.weight(.semibold))
            Text("MP4, MOV, WEBM, AVI, MKV and more.\nYou can drop many at once, or a whole folder.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button {
                conv.pickFiles()
            } label: {
                Label("Choose Videos…", systemImage: "folder")
                    .padding(.horizontal, 8)
            }
            .controlSize(.large)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .padding(20)
        )
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder")
                .foregroundStyle(.secondary)
            Text("Save to:")
                .foregroundStyle(.secondary)
            Text(outputPath.isEmpty ? "Same folder as each video" : (outputPath as NSString).abbreviatingWithTildeInPath)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(outputPath)
            Button("Change…") { chooseFolder() }
            if !outputPath.isEmpty {
                Button("Use video's folder") { outputPath = "" }
            }
            Spacer()
            if conv.isRunning {
                ProgressView().controlSize(.small)
                Button("Stop") { conv.stop() }
            }
            Button {
                conv.convertAll(currentSettings())
            } label: {
                Text(conv.pendingCount > 1 ? "Convert \(conv.pendingCount) to GIF" : "Convert to GIF")
                    .padding(.horizontal, 10)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(conv.isRunning || conv.pendingCount == 0 || !settingsValid)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var settingsValid: Bool {
        parseTime(start) != nil && parseTime(end) != nil
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Save Here"
        panel.message = "Where should the GIFs be saved?"
        if panel.runModal() == .OK, let url = panel.url { outputPath = url.path }
    }

    private func currentSettings() -> GifSettings {
        var s = GifSettings()
        s.width = Int(width).flatMap { $0 > 0 ? $0 : nil }
        s.height = Int(height).flatMap { $0 > 0 ? $0 : nil }
        s.fit = fit
        s.fps = fps
        s.start = parseTime(start) ?? nil
        s.end = parseTime(end) ?? nil
        s.quality = quality
        s.maxBytes = limitSize && maxMB > 0 ? Int64(maxMB * 1_000_000) : nil
        s.loop = loop
        s.loopCount = loopCount
        s.outputFolder = outputPath.isEmpty ? nil : URL(fileURLWithPath: outputPath)
        s.reveal = reveal
        return s
    }
}

// MARK: - Settings panel

struct SettingsPanel: View {
    @Binding var width: String
    @Binding var height: String
    @Binding var fit: FitMode
    @Binding var fps: Int
    @Binding var start: String
    @Binding var end: String
    @Binding var quality: Quality
    @Binding var limitSize: Bool
    @Binding var maxMB: Double
    @Binding var loop: LoopMode
    @Binding var loopCount: Int
    @Binding var reveal: Bool

    private var bothSizes: Bool { !width.isEmpty && !height.isEmpty }

    var body: some View {
        Form {
            Section {
                LabeledContent("Width") {
                    HStack {
                        TextField("", text: $width, prompt: Text("Original"))
                            .frame(width: 90)
                            .multilineTextAlignment(.trailing)
                        Text("px").foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Height") {
                    HStack {
                        TextField("", text: $height, prompt: Text("Auto"))
                            .frame(width: 90)
                            .multilineTextAlignment(.trailing)
                        Text("px").foregroundStyle(.secondary)
                    }
                }
                Picker("Fit", selection: $fit) {
                    ForEach(FitMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .disabled(!bothSizes)
                HStack(spacing: 6) {
                    ForEach([("480", "480"), ("640", "640"), ("800", "800"), ("1080", "1080")], id: \.0) { item in
                        Button(item.0) { width = item.1; height = "" }
                            .controlSize(.small)
                    }
                    Button("Original") { width = ""; height = "" }
                        .controlSize(.small)
                }
            } header: {
                Text("Size")
            } footer: {
                Text(bothSizes ? fitHelp : "Leave one box empty to keep the video's shape.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Picker("Frames per second", selection: $fps) {
                    ForEach([5, 8, 10, 12, 15, 20, 24, 25, 30], id: \.self) { Text("\($0) fps").tag($0) }
                }
            } header: {
                Text("Smoothness")
            } footer: {
                Text("More frames look smoother but make a bigger file. 12–15 is a good pick.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Start") {
                    TextField("", text: $start, prompt: Text("0:00"))
                        .frame(width: 90)
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("End") {
                    TextField("", text: $end, prompt: Text("End"))
                        .frame(width: 90)
                        .multilineTextAlignment(.trailing)
                }
                if !start.isEmpty || !end.isEmpty {
                    Button("Use whole video") { start = ""; end = "" }
                        .controlSize(.small)
                }
            } header: {
                Text("Trim")
            } footer: {
                Group {
                    if parseTime(start) == nil || parseTime(end) == nil {
                        Text("Type time like 5, 1:30 or 0:12.5").foregroundStyle(.red)
                    } else if let s = parseTime(start) ?? nil, let e = parseTime(end) ?? nil, e <= s {
                        Text("End must be after start.").foregroundStyle(.red)
                    } else {
                        Text("Seconds (12) or minutes:seconds (1:30). Empty = whole video.")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
            }

            Section {
                Picker("Quality", selection: $quality) {
                    ForEach(Quality.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Toggle("Keep file under a size", isOn: $limitSize)
                if limitSize {
                    LabeledContent("Max size") {
                        HStack {
                            TextField("", value: $maxMB, format: .number)
                                .frame(width: 60)
                                .multilineTextAlignment(.trailing)
                            Text("MB").foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Quality")
            } footer: {
                Text(limitSize ? "If the GIF is too big, I'll shrink it and drop some frames until it fits."
                               : "Best = sharpest colors. Small file = lighter, a bit grainier.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Loop") {
                Picker("Loop", selection: $loop) {
                    ForEach(LoopMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if loop == .count {
                    Stepper("Play \(loopCount) times", value: $loopCount, in: 2...50)
                }
            }

            Section("When done") {
                Toggle("Show GIFs in Finder", isOn: $reveal)
            }
        }
        .formStyle(.grouped)
        .onChange(of: width) { _, v in
            let f = String(v.filter(\.isNumber).prefix(5)); if f != v { width = f }
        }
        .onChange(of: height) { _, v in
            let f = String(v.filter(\.isNumber).prefix(5)); if f != v { height = f }
        }
    }

    private var fitHelp: String {
        switch fit {
        case .keep: return "Fits inside the box. Nothing is cut or squished."
        case .crop: return "Fills the whole box. Edges may be cut off."
        case .stretch: return "Fills the whole box. The picture may look squished."
        }
    }
}

// MARK: - Row

struct JobRow: View {
    @EnvironmentObject var conv: Converter
    let job: Job

    var body: some View {
        HStack(spacing: 12) {
            statusIcon
                .font(.title2)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(job.url.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .font(.body.weight(.medium))
                Group {
                    switch job.status {
                    case .working(let p, let label):
                        HStack {
                            ProgressView(value: p).frame(maxWidth: 260)
                            Text("\(label) \(Int(p * 100))%")
                                .monospacedDigit()
                        }
                    case .done(let url, let size, let note):
                        Text("\(url.lastPathComponent) · \(formatBytes(size))" + (note.map { " · \($0)" } ?? ""))
                    case .failed(let msg):
                        Text(msg).foregroundStyle(.red)
                    case .stopped:
                        Text("Stopped")
                    case .waiting:
                        Text(detail)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            }
            Spacer()
            actions
        }
        .contextMenu {
            Button("Show Video in Finder") { NSWorkspace.shared.activateFileViewerSelecting([job.url]) }
            if case .done(let url, _, _) = job.status {
                Button("Show GIF in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                Button("Make Again") { conv.redo(job.id) }
            }
            Button("Remove from List") { conv.remove(job.id) }
        }
    }

    private var detail: String {
        guard job.probed else { return "Reading video…" }
        guard let i = job.info else { return "" }
        var parts: [String] = []
        if let w = i.width, let h = i.height { parts.append("\(w)×\(h)") }
        if let d = i.duration { parts.append(formatTime(d)) }
        parts.append("Ready")
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var statusIcon: some View {
        switch job.status {
        case .waiting: Image(systemName: "film").foregroundStyle(.secondary)
        case .working: Image(systemName: "gearshape.2").foregroundStyle(Color.accentColor)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .stopped: Image(systemName: "stop.circle").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 6) {
            if case .done(let url, _, _) = job.status {
                Button("Open") { NSWorkspace.shared.open(url) }
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } label: {
                    Label("Show in Finder", systemImage: "magnifyingglass")
                }
                Button { conv.redo(job.id) } label: { Image(systemName: "arrow.clockwise") }
                    .help("Make this GIF again with the current settings")
                    .disabled(conv.isRunning)
            }
            if !isWorking {
                Button { conv.remove(job.id) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("Remove from list")
            }
        }
        .controlSize(.small)
    }

    private var isWorking: Bool {
        if case .working = job.status { return true }
        return false
    }
}
