import SwiftUI
import AppKit
import ScreenCaptureKit

import AVFoundation

enum ReplyModel: String, CaseIterable {
    case deepSeek = "opencode-go/deepseek-v4.1-flash-fast"
    case qwen = "opencode-go/qwen3.8-flash#none"

    var title: String {
        switch self {
        case .deepSeek: "DeepSeek Flash Fast"
        case .qwen: "Qwen Flash"
        }
    }
}

@MainActor final class Live: ObservableObject {
    typealias AudioReceiver = @MainActor ([Float], Double) -> Void
    private let requestMic: () async -> Bool
    private let startMic: @MainActor (VoiceCapture, @escaping AudioReceiver) throws -> Void
    private let cli: URL
    let privacy: PrivacyWindow

    init(cli: URL = URL(fileURLWithPath: "/opt/homebrew/bin/opencode"),
         privacy: PrivacyWindow? = nil,
         requestMic: @escaping () async -> Bool = { await AVCaptureDevice.requestAccess(for: .audio) },
         startMic: @escaping @MainActor (VoiceCapture, @escaping AudioReceiver) throws -> Void = {
             try $0.start(receive: $1)
         }) {
        self.cli = cli
        self.privacy = privacy ?? PrivacyWindow()
        self.requestMic = requestMic
        self.startMic = startMic
    }

    @Published var input = ""
    @Published var model = UserDefaults.standard.string(forKey: "replyModel")
        .flatMap(ReplyModel.init(rawValue:)) ?? .deepSeek {
        didSet {
            guard model != oldValue else { return }
            UserDefaults.standard.set(model.rawValue, forKey: "replyModel")
            // Keep previous conversation history and attachments with the old model.
            session = nil
            lastRequest = ""
            reply = ""
            stopWatch()
            autoScreen = false
        }
    }
    @Published var autoSend = UserDefaults.standard.object(forKey: "autoSendVoice") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(autoSend, forKey: "autoSendVoice")
        }
    }
    @Published var lastRequest = ""
    private var maySendVoice = false
    private var initialSharing: (display: Bool, window: Bool) = (false, false)

    @Published var reply = ""
    @Published var status = "Ready"
    @Published var listening = false
    @Published var busy = false
    @Published var watching = false
    @Published var frame: NSImage?
    @Published var target = ""
    @Published var autoScreen=false
    private var snapshot:Task<Void,Never>?
    private var shotID=UUID()
    @Published var share = false
    private var capture: Task<Void,Never>?
    private var process: Process?
    var receivingReply: Bool { process != nil && !reply.isEmpty }
    private var session: String?
    private var pid: pid_t = 0
    private var speechID = UUID()
    func stopWatch(){
        capture?.cancel(); capture=nil; watching=false; frame=nil; target=""; share=false
    }
    func setDisplaySharing(_ enabled: Bool) {
        if !enabled || privacy.require(.screen) { autoScreen = enabled }
    }

    func watch(){
        if watching { stopWatch(); return }
        guard privacy.require(.screen) else { return }
        guard let app=NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else {
            reply="Focus the app you want to watch, then click Preview."; return
        }
        pid=app.processIdentifier
        target=app.localizedName ?? "Window"
        watching=true
        capture=Task {
            do {
                let content=try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
                try Task.checkCancellation()
                guard let w=content.windows.first(where:{$0.owningApplication?.processID==pid && $0.windowLayer==0 && $0.frame.width>80}) else {
                    stopWatch(); reply="No visible window. Bring the target to the front."; return
                }
                let filter=SCContentFilter(desktopIndependentWindow:w)
                let config=SCStreamConfiguration()
                let ratio=min(1.5,1440/max(w.frame.width,w.frame.height))
                config.width=max(1,Int(w.frame.width*ratio));config.height=max(1,Int(w.frame.height*ratio))
                config.showsCursor=false
                while !Task.isCancelled {
                    let image=try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
                    try Task.checkCancellation()
                    frame=NSImage(cgImage:image,size:.zero)
                    try await Task.sleep(for:.seconds(1))
                }
            } catch {
                if !Task.isCancelled {stopWatch(); reply="Preview stopped. Check Screen Recording for OpenCode Live. "+error.localizedDescription}
            }
        }
    }
    private var recorder: VoiceCapture?
    @Published var shortcutAvailable = false
    @Published var level: Float = 0
    var holding = false
    private var watchdog: Task<Void, Never>?
    private var decoder:Process?
    private var folder:URL?
    private var commands:Pipe?
    @Published var partial = ""
    private var previewing = false
    // Only a snapshot that includes the end of the most recent word can be sent.
    private var candidate: (lastVoice: Double, text: String)?

    private func completeText(for take: VoiceCapture) -> String? {
        guard let candidate, candidate.lastVoice == take.activity.lastVoice else { return nil }
        return candidate.text
    }
    private var nextPreview = 0.65
    private var retryPreviewAfter = 0.0
    private var decoding=false

    private func previewSpeech(_ take: VoiceCapture) {
        guard !previewing, let folder, take.activity.heardSpeech,
              take.activity.duration >= retryPreviewAfter,
              completeText(for: take) == nil else { return }
        // Decode the full phrase during the pause, even if we just drew a partial.
        let ending = take.activity.quiet >= 0.20
        guard ending || (take.activity.duration >= nextPreview && take.activity.quiet < 0.08) else { return }
        let id = speechID
        let url = folder.appendingPathComponent("preview.wav")
        previewing = true
        Task {
            guard speechID == id, listening else { return }
            defer {
                if speechID == id {
                    previewing = false
                    nextPreview = take.activity.duration + 0.40
                    for suffix in ["", ".txt", ".error"] {
                        try? FileManager.default.removeItem(atPath: url.path + suffix)
                    }
                }
            }
            do {
                let activity = take.activity
                try take.write(to: url)
                let text = try await decode(url, id: id)
                guard speechID == id && listening else { return }
                partial = text
                if activity.quiet >= 0.20 && activity.lastVoice == take.activity.lastVoice {
                    candidate = (activity.lastVoice, text)
                }
            } catch {
                // A missing preview must not prevent a final pass.
                if speechID == id && listening {
                    retryPreviewAfter = take.activity.duration + 1
                    shutdown()
                }
            }
        }
    }

    func warm(){
        if decoder?.isRunning==true {return}
        let p=Process(),pipe=Pipe()
        p.executableURL=Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("LiveSpeech")
        p.standardInput=pipe;p.standardOutput=FileHandle.nullDevice;p.standardError=FileHandle.nullDevice
        do {try p.run();decoder=p;commands=pipe} catch {reply=error.localizedDescription}
    }
    private func shutdown(){
        if let decoder,decoder.isRunning {decoder.terminate()}
        decoder=nil;commands=nil
    }
    private func silence(){
        speechID=UUID()
        watchdog?.cancel(); watchdog = nil; level = 0
        recorder?.stop();recorder=nil
        if decoding || previewing { shutdown() }
        decoding = false
        previewing = false
        nextPreview = 0.65
        retryPreviewAfter = 0
        partial = ""
        candidate = nil
        if let folder {try? FileManager.default.removeItem(at:folder)}
        folder=nil;listening=false
        if !busy {status="Ready"}
    }
    private func decode(_ url: URL, id: UUID) async throws -> String {
        warm()
        guard let job = decoder, let commands, job.isRunning else { throw CocoaError(.fileReadUnknown) }
        try commands.fileHandleForWriting.write(contentsOf: Data((url.path + "\n").utf8))
        // Keep the cold-start budget independent of how often we poll.
        let deadline = ContinuousClock.now.advanced(by: .seconds(96))
        while ContinuousClock.now < deadline {
            guard speechID == id else { throw CancellationError() }
            if let result = try? String(contentsOfFile: url.path + ".txt", encoding: .utf8) {
                return result.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if !job.isRunning || FileManager.default.fileExists(atPath: url.path + ".error") { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw CocoaError(.fileReadUnknown)
    }

    func finishMic() {
        guard listening else { return }
        guard let recorder, let folder else { silence(); return }
        watchdog?.cancel()
        let url = folder.appendingPathComponent("final.wav")
        recorder.stop()
        self.recorder = nil
        listening = false
        let id = speechID
        let canSend = maySendVoice && recorder.activity.heardSpeech
        busy = true
        decoding = true
        status = "Transcribing"
        Task {
            do {
                guard speechID == id else { return }
                let text: String
                if let complete = completeText(for: recorder), !complete.isEmpty {
                    text = complete
                } else {
                    try recorder.write(to: url)
                    text = try await decode(url, id: id)
                }
                guard speechID == id else { return }
                if !SpeechBoundary.containsRequest(text) { reply = "No speech detected. Check Sound → Input." }
                else {
                    decoding = false
                    busy = false
                    silence()
                    if canSend && autoSend && initialSharing == (autoScreen, share) {
                        submit(text, voice: true)
                    } else {
                        reply = ""
                        input += (input.isEmpty ? "" : " ") + text
                    }
                    return
                }
                decoding = false
            } catch {
                guard speechID == id else { return }
                reply = "Couldn’t transcribe. Check the local Parakeet v3 model."
            }
            busy = false
            silence()
        }
    }
    func mic(){
        guard !busy else{return}
        if listening {finishMic();return}
        silence();let id=speechID
        maySendVoice = autoSend
        initialSharing = (autoScreen, share)
        listening=true;status="Starting…"
        Task { [self] in
            let allowed = await requestMic()
            guard speechID==id,listening else{return}
            guard allowed else {
                silence()
                privacy.require(.microphone)
                return
            }
            do {
                let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
                folder=dir
                let take = VoiceCapture()
                recorder = take
                try startMic(take) { [weak self] samples, rate in
                    guard let self, self.speechID == id, self.listening else { return }
                    self.receive(samples, rate: rate)
                }
                status = "Listening"
                watchdog = Task { [weak self] in
                    var elapsed = -1.0
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(3))
                        guard let self, self.speechID == id, self.listening else { return }
                        if elapsed == take.activity.duration {
                            self.silence()
                            self.reply = "Microphone stopped. Check Sound → Input."
                            return
                        }
                        elapsed = take.activity.duration
                    }
                }
            } catch {silence();reply=error.localizedDescription}
        }
    }
    private func receive(_ samples: [Float], rate: Double) {
        guard let recorder else { return }
        do {
            let delay = completeText(for: recorder).map(SpeechBoundary.requiredQuiet) ?? 1.6
            let end = try recorder.append(samples, rate: rate, holding: holding, pauseAfter: delay)
            level = recorder.level
            status = "Listening · \(Int(recorder.activity.duration))s"
            switch end {
            case .pause: finishMic()
            case .limit:
                maySendVoice = false
                finishMic()
            case .timeout:
                silence()
                reply = "No speech detected. Check Sound → Input."
            case nil: previewSpeech(recorder)
            }
        } catch {
            silence()
            reply = error.localizedDescription
        }
    }

    func stop(){
        shotID=UUID();snapshot?.cancel();snapshot=nil
        let decoderWasRunning = decoding
        silence()
        if let p=process {process=nil;if p.isRunning {p.terminate()}}
        if let session, busy, decoderWasRunning == false {
            let p=Process();p.executableURL = cli
            p.arguments=["api","POST","/api/session/"+session+"/interrupt","-d","{}"]
            try? p.run()
        }
        busy=false;status="Ready"
    }
    func send(){
        if listening {finishMic();return}
        let text=input.trimmingCharacters(in:.whitespacesAndNewlines)
        submit(text, voice: false)
    }

    private func submit(_ text: String, voice: Bool) {
        guard !busy, !text.isEmpty else { return }
        silence()
        // Preserve unrelated typed text. Keep the dictated request editable if
        // permission, capture or CLI startup fails before dispatch.
        let preserveDraft = voice && !input.isEmpty
        if voice && !preserveDraft { input = text }
        if voice {
            lastRequest = text
            reply = ""
        }
        if share || autoScreen {
            guard privacy.require(.screen) else { return }
        }
        if share || !autoScreen { launch(text, nil, preserveDraft: preserveDraft); return }
        let token=UUID();shotID=token
        busy=true;status="Capturing display"
        let mouse=NSEvent.mouseLocation
        let screen=NSScreen.screens.first{$0.frame.contains(mouse)} ?? NSScreen.main
        let number=screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        snapshot=Task {
            do {
                let content=try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:true)
                guard let display=content.displays.first(where:{$0.displayID==number?.uint32Value}) else {throw CocoaError(.fileReadUnknown)}
                let filter=SCContentFilter(display:display,excludingApplications:content.applications.filter{$0.processID==getpid()},exceptingWindows:[])
                filter.includeMenuBar=true
                let cfg=SCStreamConfiguration()
                let scale=min(1920.0/Double(display.width),Double(filter.pointPixelScale))
                cfg.width=Int(Double(display.width)*scale);cfg.height=Int(Double(display.height)*scale)
                cfg.showsCursor=true
                let image=try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:cfg)
                guard shotID==token else{return}
                guard let jpg=NSBitmapImageRep(cgImage:image).representation(using:.jpeg,properties:[.compressionFactor:0.88]) else {throw CocoaError(.fileWriteUnknown)}
                busy=false;status="Ready";snapshot=nil
                launch(text, jpg, preserveDraft: preserveDraft)
            } catch {
                guard shotID==token else{return}
                snapshot=nil;busy=false;status="Ready"
                reply="Nothing sent. Allow Screen Recording for OpenCode Live and reopen it, or turn off Send display. "+error.localizedDescription
            }
        }
    }
    private func launch(_ text:String,_ display:Data?, preserveDraft: Bool){
        var args=["run","--archived","--format","json","--agent","desktop","-m",model.rawValue]
        if let session {args += ["--session",session]}
        var file:URL?
        if share || display != nil {
            guard let jpg=display ?? frame?.tiffRepresentation.flatMap({NSBitmapImageRep(data:$0)})?.representation(using:.jpeg,properties:[.compressionFactor:0.8]) else {reply="Preview unavailable";return}
            let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".jpg")
            do {try jpg.write(to:url,options:.atomic)} catch {reply=error.localizedDescription;return}
            file=url;args += ["--file",url.path]
        }
        let source = share ? "Window PID \(pid) only. " : (display == nil ? "No automatic picture. Do not request screenshots unless explicitly asked. " : "Current display attached. ")
        let clock=Date().formatted(date:.abbreviated,time:.standard)+" "+TimeZone.current.identifier
        args += ["--",source+"Mac local time: "+clock+". "+text]
        share=false
        let p=Process(), pipe=Pipe()
        p.executableURL = cli
        p.arguments=args;p.standardOutput=pipe;p.standardError=pipe
        p.currentDirectoryURL=FileManager.default.temporaryDirectory
        var env=ProcessInfo.processInfo.environment;env["PATH"]="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin";p.environment=env
        do {try p.run()} catch {if let file {try? FileManager.default.removeItem(at:file)};reply=error.localizedDescription;return}
        lastRequest = text
        if !preserveDraft { input = "" }
        process=p;busy=true;reply="";status="Thinking"
        Task {
            defer {if let file {try? FileManager.default.removeItem(at:file)}}
            var last=""
            do {
                for try await line in pipe.fileHandleForReading.bytes.lines {
                    guard process===p else{return}
                    guard let obj=try? JSONSerialization.jsonObject(with:Data(line.utf8)) as? [String:Any] else {last=String(line.prefix(300));continue}
                    if let sid=obj["sessionID"] as? String {session=sid}
                    if let part=obj["part"] as? [String:Any] {
                        if let tool=part["tool"] as? String {status=tool}
                        if obj["type"] as? String=="text",let t=part["text"] as? String {reply+=t+"\n"}
                    }
                    if let error=obj["error"] {last=String(describing:error)}
                }
            } catch {last=error.localizedDescription}
            guard process===p else{return}
            if reply.isEmpty {reply=last.isEmpty ? "No response. Check OpenCode sign-in." : last; if !preserveDraft { input = text }}
            process=nil;busy=false;status="Ready"
        }
    }
}
final class MicButton:NSButton {
    weak var live:Live?
    private var down:TimeInterval?
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func mouseDown(with event:NSEvent){
        guard isEnabled,let live else{return}
        down=live.listening ? nil : event.timestamp
        live.holding = down != nil
        live.mic()
    }
    override func mouseUp(with event:NSEvent){
        defer {down=nil; live?.holding = false}
        if let down,event.timestamp-down>=0.30 {live?.finishMic()}
    }
    override func accessibilityPerformPress()->Bool {
        guard isEnabled else{return false}
        live?.mic();return true
    }
}
struct MicControl:NSViewRepresentable {
    @ObservedObject var live:Live
    func makeNSView(context:Context)->MicButton {
        let b=MicButton()
        b.live=live;b.isBordered = false;b.imagePosition = .imageOnly

        return b
    }
    func updateNSView(_ b:MicButton,context:Context){
        b.isEnabled = !live.busy
        b.toolTip = live.autoSend ? "Speak, then pause to send. Hold for longer pauses."
                                   : "Speak, then pause to review. Hold for longer pauses."
        let label=live.listening ? "Stop dictation":"Microphone"
        b.image=NSImage(systemSymbolName:live.listening ? "stop.circle.fill":"mic.fill",accessibilityDescription:label)
        b.contentTintColor=live.listening ? .systemRed : .white
        b.setAccessibilityLabel(label)
    }
}
extension Live {
    func sessionReset(){lastRequest = ""; silence();stopWatch();session=nil;reply="";input=""}
}
final class Floating: NSPanel {override var canBecomeKey:Bool {true}}
@MainActor final class Host:NSObject,NSApplicationDelegate {
    let live=Live()
    private var trigger: VoiceTrigger?
    let panel=Floating(contentRect:.init(x:0,y:0,width:116,height:40),styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
    func applicationDidFinishLaunching(_ notification:Notification){
        trigger = VoiceTrigger(live: live)
        panel.isFloatingPanel=true;panel.level = .floating;panel.hidesOnDeactivate=false;panel.isMovableByWindowBackground=true
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        let view = NSHostingView(rootView: VoicePill(live: live) { [weak self] size in
            DispatchQueue.main.async { self?.resize(size) }
        })
        view.sizingOptions = []
        panel.contentView = view
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        if let screen = NSScreen.main {
            let area = screen.visibleFrame
            panel.setFrameTopLeftPoint(.init(x: area.midX - 58, y: area.maxY - 8))
        }
        panel.orderFrontRegardless();live.warm()
    }
    private func resize(_ size: CGSize) {
        guard let area = (panel.screen ?? NSScreen.main)?.visibleFrame,
              size.width > 0, size.height > 0 else { return }
        var frame = NSRect(origin: .zero, size: size)
        frame.origin.x = min(max(area.minX, panel.frame.midX - size.width / 2), area.maxX - size.width)
        frame.origin.y = max(area.minY, min(area.maxY, panel.frame.maxY) - size.height)
        panel.setFrame(frame.integral, display: true)
        panel.invalidateShadow()
    }
    func applicationWillTerminate(_ notification:Notification){trigger?.invalidate();live.privacy.close();live.stop();live.stopWatch()}
}
#if !PANEL_TESTS
@main
struct OpenCodeLive {
    @MainActor static func main() {
        let app = NSApplication.shared
        let host = Host()
        app.delegate = host
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(host) { app.run() }
    }
}
#endif
