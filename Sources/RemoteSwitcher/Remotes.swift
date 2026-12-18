import AppKit

/// One remote Mac, as saved in remotes.json.
struct RemoteConfig: Codable, Equatable {
    /// The computer name Screen Sharing puts in the window title, before " – Locked".
    var name: String
    /// Address for vnc://. Defaults to "<name>.local".
    var host: String?
    /// A .vncloc to open for this remote instead of vnc://, when you set one. The
    /// ones Screen Sharing keeps in its own container aren't used: they disappear
    /// after a session, and reading them needs access to another app's data.
    var document: String?
    /// The window's natural size (remote screen at 100% plus the toolbar), learned
    /// when the window first opens. Screen Sharing scales down but never up, so a
    /// window larger than this only adds an empty border.
    var windowSize: CGSize?
    /// Accent colour as hex, such as "#AF52DE": the ring around the remote's
    /// window and its highlight in the bar. Assigned from a palette when missing.
    var color: String? = nil
    /// How the remote shows in the bar and menus; the computer name when empty.
    var label: String? = nil

    var title: String { label?.isEmpty == false ? label! : name }

    var vncURL: URL? {
        let address = (host?.isEmpty == false ? host! : "\(name).local")
        return URL(string: address.hasPrefix("vnc://") ? address : "vnc://\(address)")
    }
}

extension RemoteItem {
    /// The status line under a remote's name.
    var statusText: String {
        if hasActivity { return "New activity" }
        switch status {
        case .connected: return "Connected"
        case .locked: return "Locked"
        case .notConnected: return "Checking…"
        case .connecting: return "Connecting…"
        case .available: return "Available"
        case .offline: return "Offline"
        }
    }
}

/// A saved arrangement: which remotes are open, which one is in front and whether
/// they're side by side. Applying it connects the remotes in it that aren't open
/// and minimizes the open ones that aren't in it.
struct RemoteLayout: Codable, Equatable {
    var name: String
    /// Computer names; the first is in front.
    var remotes: [String]
    var sideBySide: Bool
}

enum RemoteStatus: Equatable {
    case connected, locked, connecting
    /// Not connected; Screen Sharing on it answers.
    case available
    /// Not connected and not answering.
    case offline
    /// Not connected; not checked yet.
    case notConnected

    var hasWindow: Bool { self == .connected || self == .locked }
}

struct RemoteItem: Identifiable, Equatable {
    var id: String { name }
    var name: String
    var title: String
    var status: RemoteStatus
    var isFront: Bool
    var shortcut: String?
    var color: String
    var hasActivity: Bool
}

/// The accent colours remotes get, in the order they're handed out.
enum Palette {
    static let colors: [(name: String, hex: String)] = [
        ("Purple", "#AF52DE"), ("Orange", "#FF9F0A"), ("Teal", "#30B0C7"), ("Pink", "#FF375F"),
        ("Blue", "#0A84FF"), ("Green", "#30D158"), ("Yellow", "#FFD60A"), ("Indigo", "#5E5CE6"),
    ]
}

extension NSColor {
    /// "#RRGGBB" or "RRGGBB"; nil for anything else.
    convenience init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}

/// Reads and writes ~/Library/Application Support/RemoteSwitcher/remotes.json.
/// Every remote window that shows up is added here, so the list builds itself;
/// edit the file to reorder remotes, drop one or set its host.
final class RemoteStore {
    private(set) var remotes: [RemoteConfig] = []
    private(set) var layouts: [RemoteLayout] = []

    let fileURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RemoteSwitcher", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("remotes.json")
    }()

    private struct File: Codable {
        var remotes: [RemoteConfig]
        var layouts: [RemoteLayout]? = nil
    }

    init() { load() }

    func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return }
        remotes = file.remotes
        layouts = file.layouts ?? []
        var changed = assignMissingColors()
        // Earlier versions saved Screen Sharing's private session files here.
        for index in remotes.indices where remotes[index].document.map(Self.isScreenSharingPrivate) == true {
            remotes[index].document = nil
            changed = true
        }
        if changed { save() }
    }

    /// Gives every remote without a valid colour the first palette colour no other
    /// remote uses (cycling once all are taken).
    @discardableResult
    private func assignMissingColors() -> Bool {
        var changed = false
        for index in remotes.indices where remotes[index].color.flatMap(NSColor.init(hex:)) == nil {
            let used = Set(remotes.compactMap(\.color).map { $0.uppercased() })
            let free = Palette.colors.first { !used.contains($0.hex) }
            remotes[index].color = (free ?? Palette.colors[index % Palette.colors.count]).hex
            changed = true
        }
        return changed
    }

    func color(of name: String) -> NSColor {
        remote(named: name)?.color.flatMap(NSColor.init(hex:)) ?? .controlAccentColor
    }

    func setLabel(name: String, label: String) {
        guard let index = remotes.firstIndex(where: { $0.name == name }) else { return }
        let trimmed = label.trimmingCharacters(in: .whitespaces)
        remotes[index].label = trimmed.isEmpty || trimmed == name ? nil : trimmed
        save()
    }

    /// Moves a remote to where another one is: after it when moving down the list,
    /// before it when moving up. The order sets the ⌃⌥ numbers.
    func move(_ name: String, to target: String) {
        guard name != target,
              let from = remotes.firstIndex(where: { $0.name == name }),
              let to = remotes.firstIndex(where: { $0.name == target }) else { return }
        let remote = remotes.remove(at: from)
        remotes.insert(remote, at: to)
        save()
    }

    func setColor(name: String, hex: String) {
        guard let index = remotes.firstIndex(where: { $0.name == name }) else { return }
        remotes[index].color = hex
        save()
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(File(remotes: remotes, layouts: layouts.isEmpty ? nil : layouts)) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    /// Saves a layout, replacing one with the same name.
    func saveLayout(_ layout: RemoteLayout) {
        if let index = layouts.firstIndex(where: { $0.name == layout.name }) {
            layouts[index] = layout
        } else {
            layouts.append(layout)
        }
        save()
    }

    func removeLayout(named name: String) {
        layouts.removeAll { $0.name == name }
        save()
    }

    func remote(named name: String) -> RemoteConfig? {
        remotes.first { $0.name == name }
    }

    /// A document inside Screen Sharing's sandbox: its own session file, not one you saved.
    static func isScreenSharingPrivate(_ document: String) -> Bool {
        document.contains("/Library/Containers/com.apple.ScreenSharing/")
    }

    /// Adds a remote that was seen for the first time, or updates the .vncloc it uses.
    /// Returns true when something changed.
    @discardableResult
    func learn(name: String, document: String?) -> Bool {
        let document = document.flatMap { Self.isScreenSharingPrivate($0) ? nil : $0 }
        if let index = remotes.firstIndex(where: { $0.name == name }) {
            guard let document, remotes[index].document != document else { return false }
            remotes[index].document = document
        } else {
            remotes.append(RemoteConfig(name: name, host: nil, document: document, windowSize: nil))
            assignMissingColors()
        }
        save()
        return true
    }

    func learnSize(name: String, size: CGSize) {
        guard let index = remotes.firstIndex(where: { $0.name == name }), remotes[index].windowSize == nil else { return }
        remotes[index].windowSize = CGSize(width: size.width.rounded(), height: size.height.rounded())
        save()
    }

    func add(name: String, host: String?) {
        guard remote(named: name) == nil else { return }
        remotes.append(RemoteConfig(name: name, host: host, document: nil, windowSize: nil))
        assignMissingColors()
        save()
    }

    func remove(name: String) {
        remotes.removeAll { $0.name == name }
        save()
    }
}

/// Screen Sharing titles its windows "studio – Locked"; the computer name comes first.
enum WindowTitle {
    static func parse(_ title: String) -> (name: String, locked: Bool)? {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != "Screen Sharing" else { return nil }
        for separator in [" – ", " — ", " - "] {
            if let range = trimmed.range(of: separator) {
                let name = String(trimmed[..<range.lowerBound])
                let rest = trimmed[range.upperBound...]
                return (name, rest.localizedCaseInsensitiveContains("locked"))
            }
        }
        return (trimmed, false)
    }
}
