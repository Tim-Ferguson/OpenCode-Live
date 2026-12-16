import SwiftUI

@MainActor
final class PrivacyWindow {
    private var panel: NSPanel?
    private var polling: Task<Void, Never>?
    private var completion: ((Bool) -> Void)?
    @Published private(set) var current: PrivacyAccess?
    private let granted: (PrivacyAccess) -> Bool
    private let open: (URL) -> Void

    init(granted: @escaping (PrivacyAccess) -> Bool = { $0.granted },
         open: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) }) {
        self.granted = granted
        self.open = open
    }

    @discardableResult
    func require(_ access: PrivacyAccess, application: URL? = Bundle.main.bundleURL,
                 completed: ((Bool) -> Void)? = nil) -> Bool {
        if granted(access) {
            if current == access { close(granted: true) }
            return true
        }
        if current == access {
            panel?.orderFrontRegardless()
            open(access.settingsURL)
            return false
        }
        close()
        current = access
        completion = completed
        let card = PrivacyCard(access: access, application: application, reopen: { [weak self] in
            self?.open(access.settingsURL)
        }, dismiss: { [weak self] in self?.close() })
        let view = NSHostingView(rootView: card)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                            styleMask: [.nonactivatingPanel, .borderless],
                            backing: .buffered, defer: false)
        panel.contentView = view
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        self.panel = panel
        position(panel)
        panel.orderFrontRegardless()
        open(access.settingsURL)
        polling = Task { [weak self, weak panel] in
            for tick in 0... {
                do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
                guard let self, let panel, self.panel === panel else { return }
                if self.granted(access) {
                    self.close(granted: true)
                    return
                }
                if tick == 0 { self.position(panel) }
            }
        }
        return false
    }

    func close(granted: Bool = false) {
        polling?.cancel()
        polling = nil
        panel?.orderOut(nil)
        panel = nil
        current = nil
        let callback = completion
        completion = nil
        callback?(granted)
    }

    private func position(_ panel: NSPanel) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        var x = area.minX + 16
        var top = area.midY + panel.frame.height / 2
        // Use only window bounds. Leave the Settings permission list uncovered.
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first,
           let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]],
           let settings = windows.first(where: {
               $0["kCGWindowOwnerPID"] as? Int32 == app.processIdentifier && $0["kCGWindowLayer"] as? Int == 0
           }), let rect = settings["kCGWindowBounds"] as? [String: Double],
           let left = rect["X"], let width = rect["Width"], let y = rect["Y"],
           let origin = NSScreen.screens.first?.frame.maxY {
            let beside = left - panel.frame.width - 12
            if beside >= area.minX { x = beside }
            else if left + width + panel.frame.width + 12 <= area.maxX { x = left + width + 12 }
            top = origin - y - 48
        }
        panel.setFrameTopLeftPoint(NSPoint(
            x: min(x, area.maxX - panel.frame.width - 8),
            y: max(area.minY + panel.frame.height + 8, min(area.maxY - 8, top))))
    }
}
