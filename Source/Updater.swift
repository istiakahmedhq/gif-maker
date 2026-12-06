import AppKit

/// Checks GitHub Releases for a newer version of the app.
/// Release tags look like "v1.2" or "1.2". Versions are compared number by number.
@MainActor
final class Updater {
    static let shared = Updater()
    static let repo = "istiakahmedhq/gif-maker"

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    private var checking = false

    /// `userAsked`: true when the person picked "Check for Updates…".
    /// Then we also say "you're up to date" or show errors. Otherwise we stay quiet.
    func check(userAsked: Bool) {
        guard !checking else { return }
        checking = true
        Task {
            defer { checking = false }
            do {
                let release = try await fetchLatest()
                let latest = release.version
                let skipped = UserDefaults.standard.string(forKey: "skippedVersion")
                if Self.isNewer(latest, than: currentVersion) {
                    if !userAsked && skipped == latest { return }
                    showUpdate(release)
                } else if userAsked {
                    info("You're up to date", "GIF Maker \(currentVersion) is the newest version.")
                }
            } catch {
                if userAsked {
                    info("Couldn't check for updates", "Please check your internet and try again.")
                }
            }
        }
    }

    struct Release {
        var version: String
        var page: URL
        var download: URL?
        var notes: String
    }

    /// Tries the GitHub API first (has release notes). If that fails (for example the
    /// API's hourly limit), it follows the public "releases/latest" link instead.
    private func fetchLatest() async throws -> Release {
        if let r = try? await fetchFromAPI() { return r }
        return try await fetchFromRedirect()
    }

    private func fetchFromRedirect() async throws -> Release {
        var req = URLRequest(url: URL(string: "https://github.com/\(Self.repo)/releases/latest")!)
        req.httpMethod = "HEAD"
        req.timeoutInterval = 15
        let (_, resp) = try await URLSession.shared.data(for: req)
        guard let final = resp.url, final.path.contains("/releases/tag/") else {
            throw URLError(.badServerResponse)
        }
        let tag = final.lastPathComponent.removingPercentEncoding ?? final.lastPathComponent
        let version = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        let dmg = URL(string: "https://github.com/\(Self.repo)/releases/download/\(tag)/GIF-Maker.dmg")
        return Release(version: version, page: final, download: dmg, notes: "")
    }

    private func fetchFromAPI() async throws -> Release {
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("GIF-Maker-App", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String,
              let html = (obj["html_url"] as? String).flatMap(URL.init(string:)) else {
            throw URLError(.badServerResponse)
        }
        var download: URL?
        if let assets = obj["assets"] as? [[String: Any]] {
            let urls = assets.compactMap { ($0["browser_download_url"] as? String).flatMap(URL.init(string:)) }
            download = urls.first { $0.pathExtension == "dmg" } ?? urls.first { $0.pathExtension == "zip" }
        }
        let version = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        return Release(version: version, page: html, download: download, notes: obj["body"] as? String ?? "")
    }

    static func parts(_ v: String) -> [Int] {
        v.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            .split(separator: ".")
            .map { Int($0.prefix { $0.isNumber }) ?? 0 }
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0
            let q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    private func showUpdate(_ r: Release) {
        let alert = NSAlert()
        alert.messageText = "A new version of GIF Maker is ready"
        var text = "Version \(r.version) is out. You have \(currentVersion)."
        let notes = r.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty { text += "\n\nWhat's new:\n" + String(notes.prefix(600)) }
        text += "\n\nTo update: download it, open the file, and drag GIF Maker into Applications (choose Replace)."
        alert.informativeText = text
        alert.addButton(withTitle: "Download Update")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Skip This Version")
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            NSWorkspace.shared.open(r.download ?? r.page)
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(r.version, forKey: "skippedVersion")
        default:
            break
        }
    }

    private func info(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }
}
