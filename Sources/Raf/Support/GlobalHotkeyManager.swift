import Carbon
import Foundation

/// Registers system-wide hotkeys without requiring Accessibility permissions:
/// Option+Space toggles the shelf, Command+Shift+V quick-pastes the latest
/// clipboard text (the paste itself needs Accessibility; see ShelfController).
@MainActor
final class GlobalHotkeyManager {
    private static let signature: OSType = 0x5241_4631  // "RAF1"
    private static let shelfHotKeyID: UInt32 = 1
    private static let quickPasteHotKeyID: UInt32 = 2

    private var shelfHotKeyRef: EventHotKeyRef?
    private var quickPasteHotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private let onTrigger: @MainActor () -> Void
    private let onQuickPaste: @MainActor () -> Void

    init(
        onTrigger: @escaping @MainActor () -> Void,
        onQuickPaste: @escaping @MainActor () -> Void = {}
    ) {
        self.onTrigger = onTrigger
        self.onQuickPaste = onQuickPaste
    }

    func unregister() {
        setEnabled(false)
        setQuickPasteEnabled(false)
    }

    func setEnabled(_ enabled: Bool) {
        setHotKey(
            enabled, id: Self.shelfHotKeyID, keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey),
            ref: &shelfHotKeyRef)
    }

    func setQuickPasteEnabled(_ enabled: Bool) {
        setHotKey(
            enabled,
            id: Self.quickPasteHotKeyID,
            keyCode: UInt32(kVK_ANSI_V),
            modifiers: UInt32(cmdKey | shiftKey),
            ref: &quickPasteHotKeyRef
        )
    }

    private func setHotKey(
        _ enabled: Bool,
        id: UInt32,
        keyCode: UInt32,
        modifiers: UInt32,
        ref: inout EventHotKeyRef?
    ) {
        if enabled {
            installHandlerIfNeeded()
            guard ref == nil else { return }

            let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
            var newRef: EventHotKeyRef?
            if RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &newRef) == noErr {
                ref = newRef
            }
        } else {
            if let ref {
                UnregisterEventHotKey(ref)
            }
            ref = nil
            removeHandlerIfUnused()
        }
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let userData = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return noErr }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return noErr }

                let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    switch hotKeyID.id {
                    case GlobalHotkeyManager.shelfHotKeyID:
                        manager.onTrigger()
                    case GlobalHotkeyManager.quickPasteHotKeyID:
                        manager.onQuickPaste()
                    default:
                        break
                    }
                }
                return noErr
            },
            1,
            &eventType,
            userData,
            &eventHandlerRef
        )

        if status != noErr {
            eventHandlerRef = nil
        }
    }

    private func removeHandlerIfUnused() {
        guard shelfHotKeyRef == nil, quickPasteHotKeyRef == nil, let eventHandlerRef else { return }
        RemoveEventHandler(eventHandlerRef)
        self.eventHandlerRef = nil
    }
}
