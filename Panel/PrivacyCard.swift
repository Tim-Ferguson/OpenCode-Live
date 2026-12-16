import SwiftUI
import UniformTypeIdentifiers

struct PrivacyCard: View {
    let access: PrivacyAccess
    let application: URL?
    let reopen: () -> Void
    let dismiss: () -> Void

    private var name: String {
        application?.deletingPathExtension().lastPathComponent ?? "the app named by macOS"
    }

    private var instruction: String {
        if access == .microphone || application == nil {
            return "Turn on \(name) in System Settings."
        }
        return "Drag \(name) into the list, then turn on its switch."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "lock.shield.fill").foregroundStyle(.mint)
                Text(access.title).font(.headline)
                Spacer()
                Button(action: dismiss) {
                    Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
                }.accessibilityLabel("Dismiss")
            }
            Text(instruction).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let application, access != .microphone {
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: application.path))
                        .resizable().frame(width: 32, height: 32)
                    Text(name).fontWeight(.medium).lineLimit(1)
                    Spacer()
                    Label("Drag", systemImage: "hand.draw").font(.callout).foregroundStyle(.mint)
                }.padding(10).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                    .onDrag { Self.dragItem(application) }
                    .accessibilityHint("Drag this app into System Settings")
            }
            HStack {
                Button("Open Settings", systemImage: "arrow.up.right", action: reopen)
                    .foregroundStyle(.mint)
                Spacer()
                if let application, access != .microphone {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([application])
                    }
                }
            }.font(.caption)
        }
        .buttonStyle(.plain)
        .padding(16)
        .frame(width: 282)
        .fixedSize()
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(white: 0.10))
                .strokeBorder(.white.opacity(0.18))
        }
        .environment(\.colorScheme, .dark)
    }

    static func dragItem(_ url: URL) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.suggestedName = url.lastPathComponent
        provider.registerDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier,
                                            visibility: .all) { completion in
            completion(url.dataRepresentation, nil)
            return nil
        }
        return provider
    }
}
