import AppKit
import SwiftUI

/// The setup window: every permission Remote Switcher uses, whether it's on, and a
/// button to turn it on. Shown at first launch, whenever Accessibility is missing,
/// and from the menu (Permissions…). It rechecks every second while open, so a
/// switch flipped in System Settings shows up here straight away.
enum Permissions {
    static func requestAccessibility() {
        // Adds the app to the Accessibility list and shows macOS's own prompt once;
        // opening the list as well covers the times that prompt doesn't appear.
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        open("Privacy_Accessibility")
    }

    static func openLocalNetworkSettings() { open("Privacy_LocalNetwork") }

    private static func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}

final class PermissionsModel: ObservableObject {
    @Published var accessibility = AXIsProcessTrusted()
    @Published var screenRecording = Previews.allowed
    @Published var localNetwork: Reachability.LocalNetwork = .unknown
    /// Screen Recording was asked for in this run. macOS applies it only to a
    /// process started after it was switched on, so offer a relaunch.
    @Published var askedScreenRecording = false

    var onCheckNetwork: () -> Void = {}
    var onDone: () -> Void = {}
}

final class PermissionsWindow: NSObject, NSWindowDelegate {
    let model = PermissionsModel()
    /// Where the Local Network state comes from (the reachability checks).
    var localNetwork: () -> Reachability.LocalNetwork = { .unknown }
    var onClose: () -> Void = {}

    private var window: NSWindow?
    private var timer: Timer?

    func show() {
        if window == nil {
            let hosting = NSHostingView(rootView: PermissionsView(model: model))
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: hosting.fittingSize),
                                  styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.title = "Set up Remote Switcher"
            window.contentView = hosting
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        update()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.update() }
    }

    func close() { window?.close() }

    private func update() {
        let accessibility = AXIsProcessTrusted(), screenRecording = Previews.allowed, network = localNetwork()
        if model.accessibility != accessibility { model.accessibility = accessibility }
        if model.screenRecording != screenRecording { model.screenRecording = screenRecording }
        if model.localNetwork != network { model.localNetwork = network }
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        onClose()
    }
}

// MARK: - Views

struct PermissionsView: View {
    @ObservedObject var model: PermissionsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Set up Remote Switcher").font(.title2.weight(.semibold))
                    Text("Remote Switcher works with Screen Sharing's own windows. Turn on what you want to use; you can change it later in System Settings → Privacy & Security.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(spacing: 0) {
                PermissionRow(icon: "hand.raised.fill", tint: .blue, title: "Accessibility", tag: "Required",
                              detail: "To move, size and bring Screen Sharing's windows to the front.",
                              state: model.accessibility ? .allowed : .needed) {
                    Button("Allow…", action: Permissions.requestAccessibility)
                }
                Divider().padding(.leading, 58)
                PermissionRow(icon: "rectangle.inset.filled.and.person.filled", tint: .pink, title: "Screen Recording",
                              tag: "Previews and activity",
                              detail: "For the live pictures in the bar and the switcher, and to notice when a remote's screen changes. Nothing is recorded or saved.",
                              state: model.screenRecording ? .allowed : model.askedScreenRecording ? .relaunch : .off) {
                    if model.askedScreenRecording {
                        Button("Open settings", action: Previews.requestAccess)
                        Button("Relaunch", action: Previews.relaunch)
                    } else {
                        Button("Allow…") {
                            model.askedScreenRecording = true
                            Previews.requestAccess()
                        }
                    }
                }
                Divider().padding(.leading, 58)
                PermissionRow(icon: "network", tint: .green, title: "Local Network", tag: "Online status",
                              detail: "To see which Macs on your network are online, and connect to them by name.",
                              state: model.localNetwork == .allowed ? .allowed : model.localNetwork == .denied ? .blocked : .unknown) {
                    switch model.localNetwork {
                    case .denied: Button("Open settings", action: Permissions.openLocalNetworkSettings)
                    case .unknown: Button("Check now", action: model.onCheckNetwork)
                    case .allowed: EmptyView()
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))

            Label("Remote Switcher doesn't need Files & Folders access. If macOS lists “Screen Sharing” under Remote Switcher there, you can switch it off.",
                  systemImage: "info.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button(model.accessibility ? "Done" : "Later", action: model.onDone)
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 34)
        .padding(.bottom, 20)
        .frame(width: 560)
    }
}

enum PermissionState {
    case allowed, needed, off, relaunch, blocked, unknown

    var text: String {
        switch self {
        case .allowed: return "On"
        case .needed: return "Needed"
        case .off: return "Off"
        case .relaunch: return "Relaunch to apply"
        case .blocked: return "Blocked"
        case .unknown: return "Not checked yet"
        }
    }

    var color: Color {
        switch self {
        case .allowed: return .green
        case .needed, .blocked: return .orange
        case .relaunch: return .yellow
        case .off, .unknown: return .secondary
        }
    }
}

struct PermissionRow<Actions: View>: View {
    let icon: String
    let tint: Color
    let title: String
    let tag: String
    let detail: String
    let state: PermissionState
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.gradient))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(title).font(.headline)
                    Text(tag)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                }
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: state == .allowed ? "checkmark.circle.fill" : "circle.dashed")
                    Text(state.text)
                }
                .font(.callout.weight(.medium))
                .foregroundStyle(state.color)
                if state != .allowed {
                    HStack(spacing: 6) { actions() }.controlSize(.small)
                }
            }
            .frame(minWidth: 130, alignment: .trailing)
        }
        .padding(14)
    }
}
