import AppKit
import AVFoundation

enum PrivacyAccess: String {
    case microphone = "Microphone"
    case screen = "ScreenCapture"
    case accessibility = "Accessibility"

    var title: String {
        switch self {
        case .screen: "Screen Recording"
        case .microphone, .accessibility: rawValue
        }
    }

    var settingsURL: URL {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + rawValue)!
    }

    var granted: Bool {
        switch self {
        case .microphone: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        case .screen: CGPreflightScreenCaptureAccess()
        case .accessibility: AXIsProcessTrusted()
        }
    }

    static func forTool(_ action: String) -> Self? {
        switch action {
        case "screen": .screen
        case "click", "type", "key", "press", "tree": .accessibility
        default: nil
        }
    }

    // The service can run under OpenCode Desktop or a terminal. Follow its
    // parents rather than suggesting an unrelated app just because it exists.
    static func hostApplication() -> URL? {
        var pid = getppid()
        while pid > 1 {
            if let url = NSRunningApplication(processIdentifier: pid)?.bundleURL,
               url.pathExtension == "app" { return url }
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout.size(ofValue: info))
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
                  info.pbi_ppid != pid else { break }
            pid = pid_t(info.pbi_ppid)
        }
        return nil
    }
}
