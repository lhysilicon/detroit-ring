// Settings.swift — the handful of switches in the right-click menu, and the two languages.
import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

/// English, or Chinese when that is the system's first language.
enum Lang {
    static var chinese = Locale.preferredLanguages.first?.hasPrefix("zh") ?? false
}
func L(_ en: String, _ zh: String) -> String { Lang.chinese ? zh : en }

final class Settings: ObservableObject {
    static var store = UserDefaults.standard           // a test brings its own
    private static func flag(_ key: String, _ fallback: Bool) -> Bool { store.object(forKey: key) as? Bool ?? fallback }

    @Published var eggs = flag("eggsOn", true) { didSet { Self.store.set(eggs, forKey: "eggsOn") } }
    @Published var notifyDone = flag("notifyDone", true) { didSet { Self.store.set(notifyDone, forKey: "notifyDone") } }
    @Published var notifyWaiting = flag("notifyWaiting", false) { didSet { Self.store.set(notifyWaiting, forKey: "notifyWaiting") } }
    @Published var hideTitles = flag("hideTitles", false) { didSet { Self.store.set(hideTitles, forKey: "hideTitles") } }
    @Published var hotkey = flag("hotkeyOn", true) { didSet { Self.store.set(hotkey, forKey: "hotkeyOn") } }

    /// Bundle ids whose sessions get no ring: `defaults write com.detroitring.app ignoreApps -array md.obsidian`
    static var ignoredApps: Set<String> { Set(store.stringArray(forKey: "ignoreApps") ?? []) }
}

/// Start at login, through the system's own list (System Settings → General → Login Items).
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }
    /// false = macOS refused; the caller opens the right settings page.
    @discardableResult
    static func set(_ on: Bool) -> Bool {
        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() } catch { return false }
        return isOn == on
    }
}

enum SMAppServiceSettings { static func open() { SMAppService.openSystemSettingsLoginItems() } }

/// One system-wide key, ⌃⌥D. RegisterEventHotKey needs no permission: the system hands over this one key and nothing else.
final class Hotkey {
    static let label = "⌃⌥D"
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) { self.action = action }

    /// false = another app owns the key.
    @discardableResult
    func set(_ on: Bool) -> Bool {
        if !on {
            if let r = ref { UnregisterEventHotKey(r); ref = nil }
            return true
        }
        if ref != nil { return true }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, me in
                guard let me else { return noErr }
                Unmanaged<Hotkey>.fromOpaque(me).takeUnretainedValue().action()
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x44524E47), id: 1)      // "DRNG"
        return RegisterEventHotKey(UInt32(kVK_ANSI_D), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref) == noErr
    }
}
