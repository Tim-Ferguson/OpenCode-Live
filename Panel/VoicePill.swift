import SwiftUI

struct VoicePill: View {
    @ObservedObject var live: Live
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var permissions = false
    @State private var showReply = true
    let resize: (CGSize) -> Void

    private var sharing: Bool { live.autoScreen || live.share }
    private var detail: String {
        if live.countdown > 0 { return expanded ? "Sending in \(live.countdown)s" : live.input }
        if live.listening || live.busy {
            return expanded || live.partial.isEmpty ? live.status : live.partial
        }
        if expanded { return permissions ? "Permissions" : "OpenCode Live" }
        if !live.input.isEmpty { return live.input }
        return showReply ? live.reply.trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }
    private var width: CGFloat {
        if expanded { return 382 }
        if !detail.isEmpty { return 316 }
        return sharing || live.autoSend ? 148 : 116
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 7) {
                MicControl(live: live).frame(width: 28, height: 28)
                    .background(.white.opacity(0.10), in: Circle())
                Button {
                    permissions = false
                    expanded.toggle()
                } label: {
                    HStack(spacing: 8) {
                        if detail.isEmpty || live.listening { waveform }
                        if sharing {
                            Image(systemName: live.share ? "macwindow" : "display")
                                .foregroundStyle(.orange).accessibilityLabel("Sharing enabled")
                        } else if live.autoSend && !expanded {
                            Image(systemName: "bolt.fill").foregroundStyle(.mint)
                                .accessibilityLabel("Auto-send enabled")
                        }
                        if !detail.isEmpty {
                            Text(detail).lineLimit(1)
                                .truncationMode(live.listening ? .head : .tail)
                                .font(.system(size: 13, weight: .medium))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
                    }.frame(height: 28).contentShape(Rectangle())
                }.help(expanded ? "Collapse" : "Show transcript and controls")
                if live.countdown > 0 {
                    Button("Cancel · \(live.countdown)s") { live.cancelPending() }.foregroundStyle(.mint)
                } else if live.listening || live.busy {
                    Button { live.stop() } label: {
                        Image(systemName: "xmark.circle.fill").font(.title3)
                    }.help("Cancel").accessibilityLabel("Cancel")
                } else if expanded {
                    Button { permissions.toggle() } label: {
                        Image(systemName: permissions ? "keyboard" : "lock.shield")
                    }.help(permissions ? "Back to request" : "Permissions")
                        .accessibilityLabel(permissions ? "Back to request" : "Permissions")
                    Button { live.sessionReset() } label: { Image(systemName: "plus.bubble") }
                        .help("New conversation").accessibilityLabel("New conversation")
                    Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                        .help("Quit").accessibilityLabel("Quit")
                }
            }.buttonStyle(.plain).padding(.leading, 6).padding(.trailing, 14).frame(height: 40)
            if expanded {
                if permissions { Permissions() }
                else { Composer(live: live) }
            }
        }
        .frame(width: width)
        .fixedSize()
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.14), Color(white: 0.045)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.white.opacity(0.16))
                }
        }
        .background(GeometryReader { proxy in
            Color.clear.onChange(of: proxy.size, initial: true) { _, size in resize(size) }
        })
        .task(id: live.busy || live.listening ? "" : live.reply) {
            showReply = true
            guard !live.busy, !live.listening, !live.reply.isEmpty else { return }
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            showReply = false
        }
        .onChange(of: live.listening) { _, active in if active { permissions = false } }
        .onChange(of: live.input) { _, value in
            if !value.isEmpty && (!live.autoSend || sharing) { expanded = true }
        }
        .onExitCommand {
            if live.countdown > 0 { live.cancelPending() }
            else if live.listening || live.busy { live.stop() }
            else { expanded = false }
        }
    }

    private var waveform: some View {
        HStack(spacing: 2) {
            ForEach(0..<9, id: \.self) { n in
                let peak = [4, 8, 15, 10, 20, 12, 6, 10, 4][n]
                Capsule().fill(.mint).frame(width: 2.5, height: CGFloat(peak) *
                    (live.listening ? 0.28 + CGFloat(live.level) : 0.85))
            }
        }.animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: live.level)
            .accessibilityHidden(true)
    }
}
