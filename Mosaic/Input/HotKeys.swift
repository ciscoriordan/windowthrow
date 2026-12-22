import AppKit
import Carbon.HIToolbox

@MainActor
final class HotKeys {
    private static let signature: OSType = 0x4D_4F_53_41
    private var handler: EventHandlerRef?
    private var registrations: [EventHotKeyRef] = []
    private var shortcuts: [UInt32: BindingRule] = [:]
    var onShortcut: ((BindingRule) -> Void)?

    func replace(with bindings: [BindingRule]) -> Set<UUID> {
        clear()
        if handler == nil {
            var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var identifier = EventHotKeyID()
                let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                               EventParamType(typeEventHotKeyID), nil,
                                               MemoryLayout<EventHotKeyID>.size, nil, &identifier)
                guard result == noErr, identifier.signature == HotKeys.signature else {
                    return OSStatus(eventNotHandledErr)
                }
                return MainActor.assumeIsolated {
                    let owner = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
                    guard let shortcut = owner.shortcuts[identifier.id] else { return OSStatus(eventNotHandledErr) }
                    DispatchQueue.main.async { owner.onShortcut?(shortcut) }
                    return noErr
                }
            }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        var failed: Set<UUID> = []
        for (index, binding) in bindings.enumerated() {
            guard case .keyboard(let shortcut) = binding.trigger else { continue }
            guard handler != nil else {
                failed.insert(binding.id)
                continue
            }
            let id = UInt32(index + 1)
            var registration: EventHotKeyRef?
            let status = RegisterEventHotKey(shortcut.key, shortcut.modifiers.carbon,
                                             EventHotKeyID(signature: Self.signature, id: id),
                                             GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &registration)
            if status == noErr, let registration {
                registrations.append(registration)
                shortcuts[id] = binding
            } else {
                failed.insert(binding.id)
            }
        }
        return failed
    }

    func clear() {
        registrations.forEach { UnregisterEventHotKey($0) }
        registrations.removeAll()
        shortcuts.removeAll()
    }

    func stop() {
        clear()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}
