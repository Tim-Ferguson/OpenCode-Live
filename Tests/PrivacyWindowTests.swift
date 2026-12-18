import SwiftUI

@main
struct PrivacyWindowTests {
    @MainActor static func main() async throws {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let fixture = URL(fileURLWithPath: "/Applications/Voice Test.app", isDirectory: true)
        var permissions: Set<PrivacyAccess> = [.screen]
        var opened: [URL] = []
        var results: [Bool] = []
        let guide = PrivacyWindow(granted: { permissions.contains($0) }, open: { opened.append($0) })
        precondition(guide.require(.screen))
        precondition(opened.isEmpty && guide.current == nil)
        precondition(!guide.require(.accessibility, application: fixture) { results.append($0) })
        precondition(opened == [PrivacyAccess.accessibility.settingsURL])
        let panel = application.windows.first { $0.isVisible && $0 is NSPanel }!
        func dragView(in view: NSView) -> ApplicationDragView? {
            if let source = view as? ApplicationDragView { return source }
            return view.subviews.compactMap { dragView(in: $0) }.first
        }
        panel.contentView?.layoutSubtreeIfNeeded()
        let source = dragView(in: panel.contentView!)!
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        precondition(pasteboard.writeObjects([source.url! as NSURL]))
        precondition(pasteboard.string(forType: .fileURL) == fixture.absoluteString)
        precondition(!guide.require(.accessibility))
        precondition(application.windows.filter { $0.isVisible && $0 is NSPanel }.count == 1)
        permissions.insert(.accessibility)
        try await Task.sleep(for: .milliseconds(850))
        precondition(guide.current == nil && !panel.isVisible && results == [true])
        precondition(!guide.require(.microphone) { results.append($0) })
        precondition(opened.last == PrivacyAccess.microphone.settingsURL)
        guide.close()
        precondition(guide.current == nil && results == [true, false])
        precondition(guide.require(.accessibility))
        print("Card grant, dismissal, deduplication and file URL drag passed")
    }
}
