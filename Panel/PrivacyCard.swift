import SwiftUI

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
                    .overlay { ApplicationDrag(url: application) }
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
}

// NSItemProvider can stage a copy in the SwiftUI drag cache. Settings needs
// the exact installed file URL, so write it directly to the drag pasteboard.
private struct ApplicationDrag: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> ApplicationDragView {
        let view = ApplicationDragView()
        view.url = url
        return view
    }

    func updateNSView(_ view: ApplicationDragView, context: Context) {
        view.url = url
    }
}

final class ApplicationDragView: NSView, NSDraggingSource {
    var url: URL?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        guard let url else { return }
        let point = convert(event.locationInWindow, from: nil)
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        item.setDraggingFrame(NSRect(x: point.x - 20, y: point.y - 20, width: 40, height: 40),
                              contents: icon)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}
