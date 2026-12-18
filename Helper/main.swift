import AppKit
import ApplicationServices

func fail(_ message:String) -> Never {
    FileHandle.standardError.write(Data((message+"\n").utf8))
    exit(1)
}
func emit(_ value:Any) {
    guard let data = try? JSONSerialization.data(withJSONObject:value) else { fail("JSON encoding failed") }
    print(String(decoding:data,as:UTF8.self))
}
let args = Array(CommandLine.arguments.dropFirst())
let workspace = NSWorkspace.shared
// Check in the service's process tree. The panel has separate privacy grants.
if args.first == "check" {
    guard args.count == 2, let access = PrivacyAccess.forTool(args[1]) else {
        fail("Unknown permission check")
    }
    if access.granted { exit(0) }
    MainActor.assumeIsolated {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let guide = PrivacyWindow()
        let allowed = guide.require(access, application: PrivacyAccess.hostApplication()) { granted in
            if granted {
                fail("Access changed. Stop and ask the user to focus the target and try again.")
            }
            fail("Permission setup dismissed. Stop without retrying.")
        }
        if allowed { exit(0) }
        withExtendedLifetime(guide) { application.run() }
    }
    exit(1)
}
let trusted = AXIsProcessTrusted()
let screen = CGPreflightScreenCaptureAccess()
if args.first == "status" {
    emit(["accessibility":trusted,"screenRecording":screen,"version":"0.1.0"] as [String:Any])
    exit(0)
}
if args.first == "open", args.count == 2 {
    let apps = ["Safari":"com.apple.Safari","Finder":"com.apple.finder","Notes":"com.apple.Notes","Calculator":"com.apple.calculator","TextEdit":"com.apple.TextEdit","Chrome":"com.google.Chrome","Settings":"com.apple.systempreferences"]
    guard let id = apps[args[1]], let url = workspace.urlForApplication(withBundleIdentifier:id) else {fail("Unsupported or missing app")}
    workspace.openApplication(at:url, configuration:.init()) { app,error in
        guard let app else {fail(error?.localizedDescription ?? "Launch failed")}
        emit(["launched":id,"pid":app.processIdentifier] as [String:Any])
        exit(0)
    }
    RunLoop.main.run()
}
if args.first=="safari",args.count==2 {
    guard let url=URL(string:args[1]),url.scheme=="https",let host=url.host,!host.isEmpty,url.user==nil,url.password==nil,
          let safari=workspace.urlForApplication(withBundleIdentifier:"com.apple.Safari") else {fail("Expected HTTPS URL without credentials")}
    workspace.open([url],withApplicationAt:safari,configuration:.init()){ app,error in
        guard let app else {fail(error?.localizedDescription ?? "Safari could not open the link")}
        let root=AXUIElementCreateApplication(app.processIdentifier)
        var verified=false
        var title=""
        for _ in 0..<40 {
            RunLoop.current.run(until:Date(timeIntervalSinceNow:0.1))
            guard let w=attr(root,"AXFocusedWindow"),CFGetTypeID(w)==AXUIElementGetTypeID() else {continue}
            let window=w as! AXUIElement
            title=attr(window,"AXTitle") as? String ?? ""
            if let doc=attr(window,"AXDocument") as? String,let actual=URL(string:doc) {
                verified=actual.host==host && actual.path==url.path && actual.query==url.query
            }
            if verified || (host=="www.google.com" && title=="Google") {break}
        }
        emit(["pid":app.processIdentifier,"submitted":url.absoluteString,"verified":verified,"title":title] as [String:Any]);exit(0)
    }
    RunLoop.main.run()
}
guard let app = workspace.frontmostApplication else {fail("No active app")}
let pid = app.processIdentifier
let name = app.localizedName ?? "Unknown"
if args.first == "front" {
    emit(["app":name,"pid":pid] as [String:Any]); exit(0)
}
guard args.count >= 2, args[1] == String(pid) else {fail("Focus changed. Check mac_front again.")}
if args.first == "screen" {
    guard screen else {fail("Enable Screen & System Audio Recording for the host in System Settings.")}
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]]
    guard let w = windows?.first(where: { $0["kCGWindowOwnerPID"] as? Int32 == pid && $0["kCGWindowLayer"] as? Int == 0 }),
          let id = w["kCGWindowNumber"] as? Int else {fail("No visible window")}
    let p = Process()
    p.executableURL = URL(fileURLWithPath:"/usr/sbin/screencapture")
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    let file = dir.appendingPathComponent("window.jpg")
    do {
        defer { try? FileManager.default.removeItem(at:dir) }
        p.arguments = ["-x","-o","-l",String(id),"-t","jpg",file.path]
        try p.run(); p.waitUntilExit()
        if p.terminationStatus == 0 {
            FileHandle.standardOutput.write(try Data(contentsOf:file))
        }
    }
    exit(p.terminationStatus)
}
guard trusted else {fail("Enable Accessibility for the host in System Settings.")}
if args.first=="click",args.count==4 {
    guard let x=Double(args[2]),let y=Double(args[3]),(0...1000).contains(x),(0...1000).contains(y),
          let windows=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]],
          let w=windows.first(where:{$0["kCGWindowOwnerPID"] as? Int32==pid && $0["kCGWindowLayer"] as? Int==0}),
          let b=w["kCGWindowBounds"] as? [String:Double],let l=b["X"],let t=b["Y"],let width=b["Width"],let height=b["Height"] else {fail("Missing window bounds")}
    let pt=CGPoint(x:l+min(width-1,width*x/1000),y:t+min(height-1,height*y/1000))
    var hit:AXUIElement?
    var owner:pid_t=0
    guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(),Float(pt.x),Float(pt.y),&hit) == AXError.success,
          let hit,AXUIElementGetPid(hit,&owner) == AXError.success,owner==pid else {fail("Target obscured or outside app")}
    guard workspace.frontmostApplication?.processIdentifier==pid,
          let down=CGEvent(mouseEventSource:nil,mouseType:.leftMouseDown,mouseCursorPosition:pt,mouseButton:.left),
          let up=CGEvent(mouseEventSource:nil,mouseType:.leftMouseUp,mouseCursorPosition:pt,mouseButton:.left) else {fail("Focus changed")}
    for event in [down,up] {event.flags=[];event.setIntegerValueField(.mouseEventClickState,value:1);event.post(tap:.cgSessionEventTap)}
    emit(["clicked":true]);exit(0)
}
func stroke(_ key:CGKeyCode,_ flags:CGEventFlags,_ text:String=""){
    guard workspace.frontmostApplication?.processIdentifier==pid else {fail("Focus changed. Stop.")}
    for down in [true,false] {
        guard let event=CGEvent(keyboardEventSource:nil,virtualKey:key,keyDown:down) else {fail("No keyboard event")}
        event.flags=flags
        if !text.isEmpty {
            let units=Array(text.utf16)
            event.keyboardSetUnicodeString(stringLength:units.count,unicodeString:units)
        }
        event.postToPid(pid);usleep(60000)
    }
}
if args.first=="key",args.count==3 {
    let keys:[String:CGKeyCode]=["return":36,"enter":36,"tab":48,"escape":53,"space":49,"backspace":51,"left":123,"right":124,"down":125,"up":126,"a":0,"c":8,"v":9,"x":7,"z":6,"f":3,"l":37,"n":45,"t":17,"r":15,"w":13,"s":1,"b":11,"i":34,"k":40,"p":35,"o":31,"u":32,"g":5,"d":2,"e":14,"h":4,"j":38,"m":46,"y":16,"q":12,"1":18,"2":19,"3":20,"4":21,"5":23,"6":22,"7":26,"8":28,"9":25,"0":29]
    var parts=args[2].lowercased().components(separatedBy:"+")
    guard let code=keys[parts.removeLast()] else {fail("Unsupported key")}
    var flags:CGEventFlags=[]
    for mod in parts {
        switch mod {case "cmd","command":flags.insert(.maskCommand);case "shift":flags.insert(.maskShift);case "option","alt":flags.insert(.maskAlternate);case "ctrl","control":flags.insert(.maskControl);default:fail("Unknown modifier")}
    }
    stroke(code,flags);emit(["key":args[2]]);exit(0)
}
if args.first=="type",args.count==3 {
    let text=args[2]
    guard text.count<=2000,text.rangeOfCharacter(from:.controlCharacters)==nil else {fail("Use plain text without control characters")}
    let target=AXUIElementCreateApplication(pid)
    if let obj=attr(target,"AXFocusedUIElement"),CFGetTypeID(obj)==AXUIElementGetTypeID() {
        let field=obj as! AXUIElement
        if attr(field,"AXSubrole") as? String=="AXSecureTextField" {fail("Secure field")}
        if AXUIElementSetAttributeValue(field,"AXSelectedText" as CFString,text as CFString) == .success {
            emit(["inserted":text.count]);exit(0)
        }
    }
    var chunk=""
    for char in text {
        if chunk.utf16.count+String(char).utf16.count>16 {stroke(0,[],chunk);usleep(12000);chunk=""}
        chunk.append(char)
    }
    if !chunk.isEmpty {stroke(0,[],chunk)}
    emit(["charactersSent":text.count]);exit(0)
}
func attr(_ e:AXUIElement,_ key:String) -> CFTypeRef? {
    var value:CFTypeRef?
    AXUIElementCopyAttributeValue(e,key as CFString,&value)
    return value
}
let root = AXUIElementCreateApplication(pid)
AXUIElementSetMessagingTimeout(root,0.3)
guard let window = attr(root,"AXFocusedWindow"),CFGetTypeID(window)==AXUIElementGetTypeID() else {fail("No focused window")}
var queue = [window as! AXUIElement]
var items = [[String:String]]()
var index = 0
while index < queue.count && index < 300 {
    let e = queue[index]; index += 1
    let role = attr(e,"AXRole") as? String ?? ""
    let label = (attr(e,"AXTitle") as? String ?? "").isEmpty ? (attr(e,"AXDescription") as? String ?? "") : (attr(e,"AXTitle") as? String ?? "")
    if !label.isEmpty {
        items.append(["role":role,"label":String(label.prefix(120))])
    }
    if let children = attr(e,"AXChildren") as? [AXUIElement] {
        queue.append(contentsOf:children.prefix(300-queue.count))
    }
}
if args.first == "tree" {emit(["app":name,"controls":items] as [String:Any]);exit(0)}
guard args.first == "press", args.count == 3, !args[2].isEmpty else {fail("Invalid action")}
let matches = queue.filter { e in
    guard attr(e,"AXRole") as? String == "AXButton" else {return false}
    let title = attr(e,"AXTitle") as? String ?? ""
    return (title.isEmpty ? attr(e,"AXDescription") as? String : title) == args[2]
}
guard matches.count == 1, workspace.frontmostApplication?.processIdentifier == pid,
      let current = attr(root,"AXFocusedWindow"), CFEqual(current,window) else {fail("Button ambiguous, missing, or focus changed")}
guard AXUIElementPerformAction(matches[0],"AXPress" as CFString) == .success else {fail("Press failed")}
emit(["pressed":args[2]])
