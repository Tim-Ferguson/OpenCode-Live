import Foundation

@main
struct PrivacyAccessTests {
    static func main() {
        for tool in ["click", "type", "key", "press", "tree"] {
            precondition(PrivacyAccess.forTool(tool) == .accessibility)
        }
        precondition(PrivacyAccess.forTool("screen") == .screen)
        for tool in ["status", "front", "open", "safari", "unknown"] {
            precondition(PrivacyAccess.forTool(tool) == nil)
        }
        precondition(PrivacyAccess.screen.settingsURL.query == "Privacy_ScreenCapture")
        precondition(PrivacyAccess.microphone.settingsURL.query == "Privacy_Microphone")
        precondition(PrivacyAccess.accessibility.settingsURL.query == "Privacy_Accessibility")
        print("Permission routing passed")
    }
}
