import AppKit
import Security

/// Checks GitHub for a newer release and installs it over the running app. Only runs
/// when asked for from the menu. The download is only installed when it's signed with
/// this app's own Developer ID, which also keeps the permissions macOS has granted.
final class Updater {
    enum State { case idle, checking, installing }

    private(set) var state = State.idle
    /// A newer version found earlier in this run, shown in the menu.
    private(set) var available: Release?
    /// Starts the new version once it's in place.
    var relaunch: () -> Void = {}

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    var menuTitle: String {
        switch state {
        case .checking: return "Checking for updates…"
        case .installing: return "Installing \(available?.version ?? "update")…"
        case .idle: return available.map { "Update to \($0.version)…" } ?? "Check for updates…"
        }
    }

    func check() {
        guard state == .idle else { return }
        state = .checking
        Task { @MainActor in
            do {
                let release = try await Self.latestRelease()
                state = .idle
                guard Self.isNewer(release.version, than: Self.currentVersion) else {
                    available = nil
                    alert("You're up to date", "Remote Switcher \(Self.currentVersion) is the latest version.")
                    return
                }
                available = release
                offer(release)
            } catch {
                state = .idle
                alert("Couldn't check for updates", error.localizedDescription)
            }
        }
    }

    private func offer(_ release: Release) {
        let alert = NSAlert()
        alert.messageText = "Remote Switcher \(release.version) is available"
        alert.informativeText = "You have \(Self.currentVersion). Remote Switcher restarts to update; your Screen Sharing sessions stay open."
        alert.addButton(withTitle: "Install and Relaunch")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Release Notes")
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn: install(release)
        case .alertThirdButtonReturn: NSWorkspace.shared.open(release.page)
        default: break
        }
    }

    private func install(_ release: Release) {
        state = .installing
        Task { @MainActor in
            do {
                try await Self.install(release, over: Bundle.main.bundleURL)
                relaunch()
            } catch {
                state = .idle
                let alert = NSAlert()
                alert.messageText = "Couldn't install the update"
                alert.informativeText = "\(error.localizedDescription)\n\nYou can download it from GitHub instead."
                alert.addButton(withTitle: "Open Download Page")
                alert.addButton(withTitle: "Cancel")
                NSApp.activate()
                if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(release.page) }
            }
        }
    }

    private func alert(_ message: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        NSApp.activate()
        alert.runModal()
    }
}

// MARK: - Finding and installing a release

extension Updater {
    struct Release {
        let version: String
        let page: URL
        let zip: URL
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private struct Response: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }
        let tag_name: String
        let html_url: URL
        let assets: [Asset]
    }

    private static let latestURL = URL(string: "https://api.github.com/repos/estruyf/remote-switcher/releases/latest")!

    /// This app, signed with the Developer ID certificate of the team that releases it.
    private static let requirement = """
        identifier "dev.eliostruyf.RemoteSwitcher" and anchor apple generic \
        and certificate 1[field.1.2.840.113635.100.6.2.6] exists \
        and certificate leaf[field.1.2.840.113635.100.6.1.13] exists \
        and certificate leaf[subject.OU] = "9YX7DQ75N5"
        """

    /// Compares by number, so 0.3.10 is newer than 0.3.9.
    static func isNewer(_ version: String, than current: String) -> Bool {
        version.compare(current, options: .numeric) == .orderedDescending
    }

    static func latestRelease() async throws -> Release {
        var request = URLRequest(url: latestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        try expectOK(response)
        let latest = try JSONDecoder().decode(Response.self, from: data)
        guard let asset = latest.assets.first(where: { $0.name.hasSuffix(".zip") }) else {
            throw Failure("The latest release has no download.")
        }
        let tag = latest.tag_name
        return Release(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag,
                       page: latest.html_url, zip: asset.browser_download_url)
    }

    /// Downloads the release, checks it, and swaps it in for the app at `app`.
    static func install(_ release: Release, over app: URL) async throws {
        // macOS runs an app opened straight from Downloads from a read-only copy.
        guard !app.path.contains("/AppTranslocation/") else {
            throw Failure("Move Remote Switcher to the Applications folder first, then try again.")
        }
        let files = FileManager.default
        // On the app's own volume, so the swap is a rename.
        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: folder) }

        let (download, response) = try await URLSession.shared.download(from: release.zip)
        defer { try? files.removeItem(at: download) }
        try expectOK(response)

        try unzip(download, into: folder)
        let update = folder.appendingPathComponent("Remote Switcher.app")
        try verify(update, version: release.version)
        // New metadata only: the old app's quarantine flag shouldn't carry over.
        _ = try files.replaceItemAt(app, withItemAt: update, options: .usingNewMetadataOnly)
    }

    private static func expectOK(_ response: URLResponse) throws {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Failure("GitHub answered with status \(status). Try again later.") }
    }

    private static func unzip(_ zip: URL, into folder: URL) throws {
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zip.path, folder.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { throw Failure("The download couldn't be unpacked.") }
    }

    /// Throws unless `app` is an intact, genuine Remote Switcher of that version.
    static func verify(_ app: URL, version: String) throws {
        var code: SecStaticCode?
        var wanted: SecRequirement?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirement as CFString, [], &wanted) == errSecSuccess, let wanted,
              SecStaticCodeCheckValidity(code, flags, wanted) == errSecSuccess else {
            throw Failure("The download isn't signed by Remote Switcher's developer, so it wasn't installed.")
        }
        // Read from disk: Bundle caches by path.
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleShortVersionString"] as? String == version else {
            throw Failure("The download isn't version \(version), so it wasn't installed.")
        }
    }
}
