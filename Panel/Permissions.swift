import SwiftUI
import AVFoundation

struct Permissions: View {
    @State private var mic = AVCaptureDevice.authorizationStatus(for: .audio)
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Open a setting, then drag the app into the list or use the + button. Turn on its switch.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let desktop = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "ai.opencode.desktop")
                ?? installedDesktop {
                appRow(desktop, name: "OpenCode", purpose: "Desktop agent")
            } else {
                Text("For desktop tools, choose the host macOS names in the permission prompt.")
            }
            setting("Accessibility", "Clicks and typing", "Accessibility")
            setting("Screen Recording", "Window screenshots", "ScreenCapture")
            Divider()
            appRow(Bundle.main.bundleURL, name: "OpenCode Live", purpose: "Floating panel")
            setting("Screen Recording", "Preview and display sharing", "ScreenCapture")
            if mic == .notDetermined {
                Button("Request microphone access", systemImage: "mic") {
                    Task {
                        _ = await AVCaptureDevice.requestAccess(for: .audio)
                        mic = AVCaptureDevice.authorizationStatus(for: .audio)
                    }
                }.foregroundStyle(.mint)
            } else {
                setting("Microphone", mic == .authorized ? "Allowed" : "Voice input", "Microphone")
            }
            Text(message.isEmpty ? "If macOS lists another host, use that entry. Reopen the app after changes."
                                 : message)
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.buttonStyle(.plain).padding(.horizontal, 16).padding(.bottom, 16)
    }

    private var installedDesktop: URL? {
        let url = URL(fileURLWithPath: "/Applications/OpenCode.app")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private func appRow(_ url: URL, name: String, purpose: String) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 28, height: 28)
            VStack(alignment: .leading) {
                Text(name).fontWeight(.semibold)
                Text(purpose).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Label("Drag", systemImage: "hand.draw").foregroundStyle(.mint)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } label: {
                Image(systemName: "folder")
            }.accessibilityLabel("Show \(name) in Finder").help("Show in Finder")
        }.padding(9).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            .onDrag { NSItemProvider(object: url as NSURL) }
    }

    private func setting(_ name: String, _ reason: String, _ anchor: String) -> some View {
        Button {
            let link = "x-apple.systempreferences:com.apple.preference.security?Privacy_" + anchor
            if let url = URL(string: link), NSWorkspace.shared.open(url) {
                message = ""
            } else {
                message = "Open System Settings → Privacy & Security → " + name
            }
        } label: {
            HStack {
                Text(name)
                Spacer()
                Text(reason).font(.caption).foregroundStyle(.secondary)
                Image(systemName: "arrow.up.right").foregroundStyle(.mint)
            }.contentShape(Rectangle())
        }
    }
}
