import SwiftUI
import AppKit
import ScreenCaptureKit

import AVFoundation

@MainActor final class Live: ObservableObject {
    @Published var input = "" { didSet { cancelPending() } }
    @Published var autoSend = false { didSet { cancelPending() } }
    @Published var countdown = 0
    @Published var lastRequest = ""
    private var pending: Task<Void, Never>?
    private var maySendVoice = false

    func cancelPending() {
        pending?.cancel()
        pending = nil
        if countdown != 0 { countdown = 0 }
    }

    private func scheduleVoiceSend() {
        guard autoSend, !share, !autoScreen else { return }
        countdown = 2
        pending = Task { [weak self] in
            for remaining in [1, 0] {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.countdown = remaining
            }
            self?.pending = nil
            self?.send()
        }
    }

    @Published var reply = "Hold the mic while speaking or click to start and stop. Parakeet transcribes locally when you finish."
    @Published var status = "Ready"
    @Published var listening = false
    @Published var busy = false
    @Published var watching = false
    @Published var frame: NSImage?
    @Published var target = ""
    @Published var autoScreen=false { didSet { cancelPending() } }
    private var snapshot:Task<Void,Never>?
    private var shotID=UUID()
    @Published var share = false { didSet { cancelPending() } }
    private var capture: Task<Void,Never>?
    private var process: Process?
    private var session: String?
    private var pid: pid_t = 0
    private var speechID = UUID()
    func stopWatch(){
        capture?.cancel(); capture=nil; watching=false; frame=nil; target=""; share=false
    }
    func watch(){
        if watching { stopWatch(); return }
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
    @Published var level: Float = 0
    var holding = false
    private var watchdog: Task<Void, Never>?
    private var decoder:Process?
    private var folder:URL?
    private var commands:Pipe?
    @Published var partial = ""
    private var previewing = false
    private var nextPreview = 0.65
    private var decoding=false

    private func previewSpeech(_ take: VoiceCapture) {
        guard !previewing, let folder, take.activity.duration >= nextPreview else { return }
        let id = speechID
        let url = folder.appendingPathComponent("preview.wav")
        previewing = true
        Task {
            guard speechID == id, listening else { return }
            defer {
                if speechID == id {
                    previewing = false
                    nextPreview = take.activity.duration + 0.55
                    for suffix in ["", ".txt", ".error"] {
                        try? FileManager.default.removeItem(atPath: url.path + suffix)
                    }
                }
            }
            do {
                try take.write(to: url)
                let text = try await decode(url, id: id)
                if speechID == id && listening { partial = text }
            } catch {
                // A missing preview must not prevent a final pass.
                if speechID == id && listening { shutdown() }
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
        cancelPending()
        speechID=UUID()
        watchdog?.cancel(); watchdog = nil; level = 0
        recorder?.stop();recorder=nil
        if decoding || previewing { shutdown() }
        decoding = false
        previewing = false
        nextPreview = 0.65
        partial = ""
        if let folder {try? FileManager.default.removeItem(at:folder)}
        folder=nil;listening=false
        if !busy {status="Ready"}
    }
    private func decode(_ url: URL, id: UUID) async throws -> String {
        warm()
        guard let job = decoder, let commands, job.isRunning else { throw CocoaError(.fileReadUnknown) }
        try commands.fileHandleForWriting.write(contentsOf: Data((url.path + "\n").utf8))
        for _ in 0..<1200 {
            guard speechID == id else { throw CancellationError() }
            if let result = try? String(contentsOfFile: url.path + ".txt", encoding: .utf8) {
                return result.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if !job.isRunning || FileManager.default.fileExists(atPath: url.path + ".error") { break }
            try await Task.sleep(for: .milliseconds(80))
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
                try recorder.write(to: url)
                let text = try await decode(url, id: id)
                guard speechID == id else { return }
                if text.isEmpty { reply = "No speech detected. Check Sound → Input." }
                else {
                    let empty = input.isEmpty
                    input += (empty ? "" : " ") + text
                    decoding = false
                    busy = false
                    silence()
                    if empty && canSend { scheduleVoiceSend() }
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
        maySendVoice = autoSend && input.isEmpty && !autoScreen && !share
        listening=true;status="Starting…"
        Task { [self] in
            let allowed=await AVCaptureDevice.requestAccess(for:.audio)
            guard speechID==id,listening else{return}
            guard allowed else {silence();reply="Allow OpenCode Live in Privacy & Security → Microphone.";return}
            do {
                let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
                folder=dir
                let take = VoiceCapture()
                recorder = take
                try take.start { [weak self] samples, rate in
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
            let end = try recorder.append(samples, rate: rate, holding: holding)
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
            let p=Process();p.executableURL=URL(fileURLWithPath:"/opt/homebrew/bin/opencode")
            p.arguments=["api","POST","/api/session/"+session+"/interrupt","-d","{}"]
            try? p.run()
        }
        busy=false;status="Ready"
    }
    func send(){
        if listening {finishMic();return}
        let text=input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !busy,!text.isEmpty else{return}
        silence()
        if share || !autoScreen {launch(text,nil);return}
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
                launch(text,jpg)
            } catch {
                guard shotID==token else{return}
                snapshot=nil;busy=false;status="Ready"
                reply="Nothing sent. Allow Screen Recording for OpenCode Live and reopen it, or turn off Send display. "+error.localizedDescription
            }
        }
    }
    private func launch(_ text:String,_ display:Data?){
        var args=["run","--archived","--format","json","--agent","desktop","-m","opencode-go/deepseek-v4.1-flash-fast"]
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
        p.executableURL=URL(fileURLWithPath:"/opt/homebrew/bin/opencode")
        p.arguments=args;p.standardOutput=pipe;p.standardError=pipe
        p.currentDirectoryURL=FileManager.default.temporaryDirectory
        var env=ProcessInfo.processInfo.environment;env["PATH"]="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin";p.environment=env
        do {try p.run()} catch {if let file {try? FileManager.default.removeItem(at:file)};reply=error.localizedDescription;return}
        lastRequest = text
        process=p;busy=true;input="";reply="";status="Thinking"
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
            if reply.isEmpty {reply=last.isEmpty ? "No response. Check OpenCode sign-in." : last;input=text}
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
        b.live=live;b.bezelStyle = .rounded;b.imagePosition = .imageOnly
        b.toolTip="Hold to talk, or click to start and click again to stop"
        return b
    }
    func updateNSView(_ b:MicButton,context:Context){
        b.isEnabled = !live.busy
        let label=live.listening ? "Stop dictation":"Microphone"
        b.image=NSImage(systemSymbolName:live.listening ? "stop.circle.fill":"mic.fill",accessibilityDescription:label)
        b.contentTintColor=live.listening ? .systemRed : .labelColor
        b.setAccessibilityLabel(label)
    }
}
struct PanelView: View {
    @ObservedObject var live:Live
    var body: some View {
        VStack(alignment:.leading,spacing:12){
            HStack {
                Image(systemName:"waveform").foregroundStyle(.mint)
                Text("OpenCode Live").font(.headline)
                Spacer()
                Text(live.status).foregroundStyle(.secondary)
                Button {live.sessionReset()} label:{Image(systemName:"plus.bubble")}.disabled(live.busy).help("New session")
                Button {NSApp.terminate(nil)} label:{Image(systemName:"xmark")}.help("Quit")
            }.buttonStyle(.plain)
            if live.countdown > 0 {
                Button("Cancel send (\(live.countdown))") { live.cancelPending() }
            } else {
                Toggle("Auto-send voice", isOn: $live.autoSend).disabled(live.listening || live.busy)
            }
            if live.watching {
                if let frame=live.frame {Image(nsImage:frame).resizable().scaledToFit().frame(maxWidth:.infinity,maxHeight:140)}
                HStack {
                    Text(live.target).lineLimit(1)
                    Spacer()
                    Toggle("Window only next",isOn:$live.share).disabled(live.frame==nil || live.busy)
                }.font(.caption)
            }
            ScrollView {Text(live.partial.isEmpty ? live.reply : live.partial).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}.frame(height:100)
            HStack {
                MicControl(live:live).frame(width:38,height:28)
                TextField("Ask about your Mac",text:$live.input).onSubmit {live.send()}.disabled(live.busy)
                if live.listening {Button("Done"){live.finishMic()}} else if live.busy {Button("Stop"){live.stop()}}
                else {Button {live.send()} label:{Image(systemName:"arrow.up")}.buttonStyle(.borderedProminent).tint(.teal)}
            }
            HStack {
                Button(live.watching ? "End preview":"Preview window"){live.watch()}.disabled(live.busy)
                Spacer()
                Toggle("Send display",isOn:$live.autoScreen).disabled(live.busy || live.share).help("Attach the display under the pointer to each command, including the menu bar. Sent to DeepSeek via OpenCode.")
            }.font(.caption)
        }.padding(16).frame(width:390).background(.regularMaterial)
    }
}
extension Live {
    func sessionReset(){lastRequest = ""; silence();stopWatch();session=nil;reply="New conversation";input=""}
}
final class Floating: NSPanel {override var canBecomeKey:Bool {true}}
@MainActor final class Host:NSObject,NSApplicationDelegate {
    let live=Live()
    let panel=Floating(contentRect:.init(x:0,y:0,width:390,height:250),styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
    func applicationDidFinishLaunching(_ notification:Notification){
        panel.isFloatingPanel=true;panel.level = .floating;panel.hidesOnDeactivate=false;panel.isMovableByWindowBackground=true
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        let view=NSHostingView(rootView:PanelView(live:live))
        panel.contentView=view;panel.setContentSize(view.fittingSize)
        view.wantsLayer=true;view.layer?.cornerRadius=16;view.layer?.masksToBounds=true
        panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=true
        if let screen=NSScreen.main {panel.setFrameTopLeftPoint(.init(x:screen.visibleFrame.maxX-420,y:screen.visibleFrame.maxY-40))}
        panel.orderFrontRegardless();live.warm()
    }
    func applicationWillTerminate(_ notification:Notification){live.stop();live.stopWatch()}
}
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
