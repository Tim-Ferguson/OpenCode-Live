import Carbon.HIToolbox
import AppKit
import Combine

/// Register one chord with macOS. No keyboard event monitor or Accessibility grant.
@MainActor
final class VoiceTrigger: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let live: Live
    private var updates: AnyCancellable?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init(live: Live) {
        self.live = live
        super.init()
        item.button?.target = self
        item.button?.action = #selector(trigger)
        live.shortcutAvailable = registerShortcut()
        updates = Publishers.CombineLatest3(live.$listening, live.$busy, live.$countdown)
            .sink { [weak self] listening, busy, countdown in
                guard let self, let button = self.item.button else { return }
                let symbol = countdown > 0 ? "xmark.circle" : listening ? "stop.circle.fill" : "waveform"
                let action = countdown > 0 ? "Cancel send" : listening ? "Finish speaking" : "Start voice request"
                let hint = self.live.shortcutAvailable ? " (⌥⇧Space)" : ""
                button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: action)
                button.toolTip = "OpenCode Live · " + (busy ? "Working" : action + hint)
                button.isEnabled = !busy
            }
    }

    @objc private func trigger() {
        guard !live.busy else { return }
        live.holding = false
        live.mic()
    }

    private func registerShortcut() -> Bool {
        let id = EventHotKeyID(signature: 0x4F434C56, id: 1) // OCLV
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                  eventKind: UInt32(kEventHotKeyPressed))
        let target = GetApplicationEventTarget()
        let result = InstallEventHandler(target, { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard status == noErr, key.signature == 0x4F434C56, key.id == 1 else {
                return OSStatus(eventNotHandledErr)
            }
            MainActor.assumeIsolated {
                Unmanaged<VoiceTrigger>.fromOpaque(context).takeUnretainedValue().trigger()
            }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard result == noErr else { return false }
        return RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey | shiftKey),
                                   id, target, 0, &hotKey) == noErr
    }

    func invalidate() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        NSStatusBar.system.removeStatusItem(item)
    }
}
