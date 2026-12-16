import SwiftUI

struct Composer: View {
    @ObservedObject var live: Live
    private var locked: Bool { live.listening || live.busy }

    var body: some View {
        VStack(spacing: 12) {
            if live.watching {
                if let frame = live.frame {
                    Image(nsImage: frame).resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 128)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                HStack {
                    Text(live.target).lineLimit(1)
                    Spacer()
                    Toggle("Window only next", isOn: $live.share)
                        .disabled(live.frame == nil || locked)
                }.font(.caption)
            }
            if live.listening || !live.partial.isEmpty {
                Text(live.partial.isEmpty ? "Speak to see a live transcript" : live.partial)
                    .foregroundStyle(.mint).lineLimit(4).truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if !live.lastRequest.isEmpty || !live.reply.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if !live.lastRequest.isEmpty {
                            Text(live.lastRequest).foregroundStyle(.mint)
                        }
                        if !live.reply.isEmpty { Text(live.reply) }
                    }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 90)
            }
            HStack(spacing: 8) {
                TextField("Ask about your Mac", text: $live.input, axis: .vertical)
                    .lineLimit(1...5).textFieldStyle(.plain)
                    .onSubmit { live.send() }.disabled(locked)
                Button { live.send() } label: {
                    Image(systemName: "arrow.up").font(.body.bold())
                        .frame(width: 26, height: 26)
                        .foregroundStyle(.black).background(.mint, in: Circle())
                }.buttonStyle(.plain).keyboardShortcut(.return, modifiers: [])
                    .disabled(locked || live.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Send request")
            }.padding(.leading, 12).padding(6)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 15))
            HStack {
                Button(live.watching ? "End preview" : "Preview window",
                       systemImage: "macwindow", action: live.watch)
                    .buttonStyle(.plain).disabled(locked)
                Spacer()
                Toggle("Send display", isOn: Binding(get: { live.autoScreen }, set: live.setDisplaySharing))
                    .disabled(locked || live.share)
                    .help("Send the display under your pointer to the model with each request")
            }.font(.callout)
            Divider()
            HStack {
                Text("OpenCode Go")
                Spacer()
                Picker("Model", selection: $live.model) {
                    ForEach(ReplyModel.allCases, id: \.self) { model in
                        Text(model.title).tag(model)
                    }
                }
                .labelsHidden().fixedSize().disabled(locked)
                .help("Switching models starts a new conversation and turns off screen sharing.")
            }.font(.callout)
            HStack {
                Label("Start listening", systemImage: "waveform")
                Spacer()
                Text(live.shortcutAvailable ? "⌥ ⇧ Space" : "Use menu bar · Shortcut unavailable")
                    .foregroundStyle(.secondary)
            }.font(.callout)
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Auto-send voice").fontWeight(.medium)
                    Text(live.autoSend ? "Pause to send. Voice uses your sharing settings and leaves typed drafts alone."
                                       : "Pause to finish. Review your words before sending.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("Auto-send voice", isOn: $live.autoSend).labelsHidden().disabled(locked)
            }
        }.toggleStyle(.switch).controlSize(.small).tint(.mint).padding(.horizontal, 14).padding(.bottom, 14)
    }
}
