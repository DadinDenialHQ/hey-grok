import AppKit
import ApplicationServices
import Combine
import ServiceManagement

// How easily "hey Grok" triggers. Normal is the default: boost quiet speech so a normal voice
// works from across a room, without treating everyday phrases like "a rock" as the wake word.
enum WakeSensitivity: String, CaseIterable {
    case low, normal, high

    var title: String {
        switch self {
        case .low: return "Low"
        case .normal: return "Normal"
        case .high: return "High"
        }
    }

    // Upper bound on the quiet-speech boost. Loud (arm's length) audio is not boosted.
    var maxGain: Float {
        switch self {
        case .low: return 2
        case .normal: return 10
        case .high: return 18
        }
    }

    var matchWindow: TimeInterval {
        switch self {
        case .low: return 1.1
        case .normal: return 1.8
        case .high: return 2.2
        }
    }
}

// MARK: - Settings (UserDefaults)

final class Settings: ObservableObject {
    static let shared = Settings()
    let d: UserDefaults

    // Opt-in: Call and Mute keys act as Grok hotkeys in other apps only when this is on (off by default).
    @Published var allowInOtherApps: Bool { didSet { d.set(allowInOtherApps, forKey: "allowInOtherApps") } }
    @Published var allowInOtherAppsWarningConfirmed: Bool { didSet { d.set(allowInOtherAppsWarningConfirmed, forKey: "allowInOtherAppsWarningConfirmed") } }
    @Published var showAllowInOtherAppsWarning = false
    @Published var callKeyEnabled: Bool { didSet { d.set(callKeyEnabled, forKey: "callKeyEnabled"); Hotkeys.shared.apply(); KeyTapStateStore.shared.refreshFromMain() } }
    @Published var muteKeyEnabled: Bool { didSet { d.set(muteKeyEnabled, forKey: "muteKeyEnabled"); Hotkeys.shared.apply(); KeyTapStateStore.shared.refreshFromMain() } }
    @Published var callKey: AssignedHotkey {
        didSet {
            d.set(Int(callKey.keyCode), forKey: "callKeyCode")
            d.set(Int(bitPattern: UInt(callKey.modifiers)), forKey: "callKeyMods")
            if oldValue != callKey { log("call key: \(callKey.displayName)") }
            KeyTapStateStore.shared.refreshFromMain()
        }
    }
    @Published var muteKey: AssignedHotkey {
        didSet {
            d.set(Int(muteKey.keyCode), forKey: "muteKeyCode")
            d.set(Int(bitPattern: UInt(muteKey.modifiers)), forKey: "muteKeyMods")
            if oldValue != muteKey { log("mute key: \(muteKey.displayName)") }
            KeyTapStateStore.shared.refreshFromMain()
        }
    }
    @Published var recordingSlot: String? = nil
    @Published var hotkeyAssignNote = ""
    @Published var pttEnabled: Bool { didSet { d.set(pttEnabled, forKey: "pttEnabled") } }
    @Published var overlaysEnabled: Bool { didSet { d.set(overlaysEnabled, forKey: "overlaysEnabled") } }
    @Published var minimizeAfterHangUp: Bool { didSet { d.set(minimizeAfterHangUp, forKey: "minimizeAfterHangUp") } }
    @Published var startVoiceWhenCallKeyOpens: Bool { didSet { d.set(startVoiceWhenCallKeyOpens, forKey: "startVoiceWhenCallKeyOpens") } }
    @Published var overlayScale: Double { didSet { d.set(overlayScale, forKey: "overlayScale") } }
    @Published var wakeWordEnabled: Bool { didSet { d.set(wakeWordEnabled, forKey: "wakeWordEnabled"); WakeWord.shared.update() } }
    @Published var wakeSensitivity: WakeSensitivity {
        didSet {
            d.set(wakeSensitivity.rawValue, forKey: "wakeSensitivity")
            if oldValue != wakeSensitivity {
                log("wake word sensitivity: \(wakeSensitivity.title)")
                WakeWord.shared.applySensitivity(wakeSensitivity)
            }
        }
    }
    // Auto-close an idle Grok voice chat. Minutes is 1, 5, 10, 15, 30, 45, 60, or 0 (Never). The switch and Never both turn it off.
    @Published var autoCloseEnabled: Bool {
        didSet {
            d.set(autoCloseEnabled, forKey: "autoCloseEnabled")
            if oldValue != autoCloseEnabled { log("auto-close: \(autoCloseEnabled ? "on" : "off")") }
            AudioChatIdle.shared.refresh()
        }
    }
    @Published var autoCloseMinutes: Int {
        didSet {
            d.set(autoCloseMinutes, forKey: "autoCloseMinutes")
            if oldValue != autoCloseMinutes {
                log("auto-close: close after \(autoCloseDurationPhrase(autoCloseMinutes))")
            }
            AudioChatIdle.shared.refresh()
        }
    }
    @Published var tourDone: Bool { didSet { d.set(tourDone, forKey: "tourDone") } }
    @Published var loginItemOn = false
    @Published var loginItemNote = ""
    @Published var accessibilityOK = true

    init() {
        if let s = SNAPSHOT_PREFS, let u = UserDefaults(suiteName: s) { d = u } else { d = .standard }
        Settings.migrateLegacyHotkeySettings(d)
        d.register(defaults: ["allowInOtherApps": false, "allowInOtherAppsWarningConfirmed": false,
                              "callKeyEnabled": true, "muteKeyEnabled": true, "pttEnabled": true,
                              "overlaysEnabled": true, "minimizeAfterHangUp": false,
                              "startVoiceWhenCallKeyOpens": true, "wakeWordEnabled": true,
                              "autoCloseEnabled": true, "autoCloseMinutes": 15,
                              "wakeSensitivity": "normal",
                              "overlayScale": 1.0,
                              "callKeyCode": Int(KEY_F4), "callKeyMods": 0,
                              "muteKeyCode": Int(KEY_F5), "muteKeyMods": 0])
        allowInOtherApps = d.bool(forKey: "allowInOtherApps")
        allowInOtherAppsWarningConfirmed = d.bool(forKey: "allowInOtherAppsWarningConfirmed")
        callKeyEnabled = d.bool(forKey: "callKeyEnabled")
        muteKeyEnabled = d.bool(forKey: "muteKeyEnabled")
        let loadedCall = AssignedHotkey(keyCode: Int64(d.integer(forKey: "callKeyCode")),
                                        modifiers: UInt64(bitPattern: Int64(d.integer(forKey: "callKeyMods"))) & HOTKEY_CHORD_MASK)
        let loadedMute = AssignedHotkey(keyCode: Int64(d.integer(forKey: "muteKeyCode")),
                                        modifiers: UInt64(bitPattern: Int64(d.integer(forKey: "muteKeyMods"))) & HOTKEY_CHORD_MASK)
        callKey = loadedCall
        if loadedMute.overlaps(loadedCall) {
            // A saved pair that collides is put back to the defaults rather than left sharing one key.
            callKey = .defaultCall
            muteKey = .defaultMute
            d.set(Int(KEY_F4), forKey: "callKeyCode")
            d.set(0, forKey: "callKeyMods")
            d.set(Int(KEY_F5), forKey: "muteKeyCode")
            d.set(0, forKey: "muteKeyMods")
        } else {
            muteKey = loadedMute
        }
        pttEnabled = d.bool(forKey: "pttEnabled")
        overlaysEnabled = d.bool(forKey: "overlaysEnabled")
        minimizeAfterHangUp = d.bool(forKey: "minimizeAfterHangUp")
        tourDone = d.bool(forKey: "tourDone")
        startVoiceWhenCallKeyOpens = d.bool(forKey: "startVoiceWhenCallKeyOpens")
        overlayScale = min(3.0, max(0.5, d.double(forKey: "overlayScale")))
        wakeWordEnabled = d.bool(forKey: "wakeWordEnabled")
        let storedSens = d.string(forKey: "wakeSensitivity") ?? "normal"
        if let sens = WakeSensitivity(rawValue: storedSens) {
            wakeSensitivity = sens
        } else {
            wakeSensitivity = .normal
            d.set(WakeSensitivity.normal.rawValue, forKey: "wakeSensitivity")
        }
        autoCloseEnabled = d.bool(forKey: "autoCloseEnabled")
        let allowedClose = Set(AUTO_CLOSE_MINUTES)
        let storedClose = d.integer(forKey: "autoCloseMinutes")
        if allowedClose.contains(storedClose) {
            autoCloseMinutes = storedClose
        } else {
            autoCloseMinutes = 15
            d.set(15, forKey: "autoCloseMinutes")
        }
        d.removeObject(forKey: "wakePhrase")   // custom wake word removed; locked to "hey Grok"
    }

    // Existing installs stored F4/F5 names. Copy those values once onto the Call key / Mute key names.
    // Static so init can run it before the stored properties are set.
    private static func migrateLegacyHotkeySettings(_ d: UserDefaults) {
        let domainName = SNAPSHOT_PREFS ?? (Bundle.main.bundleIdentifier ?? "com.dreyhicks.grokvoice")
        let persisted = d.persistentDomain(forName: domainName) ?? [:]
        func copyBool(old: String, new: String) {
            if persisted[new] == nil, let value = persisted[old] as? Bool {
                d.set(value, forKey: new)
                log("settings: migrated \(old) -> \(new) (\(value))")
            }
        }
        copyBool(old: "f4Enabled", new: "callKeyEnabled")
        copyBool(old: "f5Enabled", new: "muteKeyEnabled")
        copyBool(old: "startVoiceWhenF4Opens", new: "startVoiceWhenCallKeyOpens")
        copyBool(old: "useF4F5PrimaryHotkeys", new: "allowInOtherApps")
        copyBool(old: "f4F5WarningConfirmed", new: "allowInOtherAppsWarningConfirmed")
    }

    // Turning Allow in other apps on asks for the one-time warning first; turning it off applies right away.
    func setAllowInOtherApps(_ on: Bool) {
        if !on {
            if allowInOtherApps { allowInOtherApps = false; log("allow in other apps: off (Call and Mute keys pass through)") }
            showAllowInOtherAppsWarning = false
            KeyTapStateStore.shared.refreshFromMain()
            return
        }
        if allowInOtherApps { return }
        if allowInOtherAppsWarningConfirmed {
            allowInOtherApps = true
            log("allow in other apps: on")
            KeyTapStateStore.shared.refreshFromMain()
        } else {
            showAllowInOtherAppsWarning = true
            log("allow in other apps: showing one-time warning")
        }
    }

    func confirmAllowInOtherAppsWarning() {
        allowInOtherAppsWarningConfirmed = true
        allowInOtherApps = true
        showAllowInOtherAppsWarning = false
        log("allow in other apps: warning confirmed, on")
        KeyTapStateStore.shared.refreshFromMain()
    }

    func cancelAllowInOtherAppsWarning() {
        showAllowInOtherAppsWarning = false
        log("allow in other apps: warning cancelled, stays off")
    }

    // Returns false and leaves the previous key in place when the new key is already the other action.
    @discardableResult
    func assignCallKey(_ key: AssignedHotkey) -> Bool {
        if key.overlaps(muteKey) {
            hotkeyAssignNote = "Call key and Mute key can't be the same. \(muteKey.displayName) is already the Mute key."
            log("hotkey: refused call key \(key.displayName) (same as mute key)")
            return false
        }
        callKey = key
        hotkeyAssignNote = ""
        return true
    }

    @discardableResult
    func assignMuteKey(_ key: AssignedHotkey) -> Bool {
        if key.overlaps(callKey) {
            hotkeyAssignNote = "Call key and Mute key can't be the same. \(callKey.displayName) is already the Call key."
            log("hotkey: refused mute key \(key.displayName) (same as call key)")
            return false
        }
        muteKey = key
        hotkeyAssignNote = ""
        return true
    }

    func resetHotkeysToDefaults() {
        HotkeyCapture.shared.cancel()
        callKey = .defaultCall
        muteKey = .defaultMute
        hotkeyAssignNote = ""
        log("hotkeys: reset to defaults (Call F4, Mute F5)")
    }

    // Restores overlay size, the Call key "start voice" option, auto-close (on, 15 minutes), wake sensitivity (Normal), and the default Call and Mute keys.
    func resetDisplayDefaults() {
        startVoiceWhenCallKeyOpens = true
        overlayScale = 1.0
        autoCloseEnabled = true
        autoCloseMinutes = 15
        wakeSensitivity = .normal
        resetHotkeysToDefaults()
        log("settings: reset to defaults")
    }

    func logStartupVoiceSettings() {
        log("call key: \(callKey.displayName)")
        log("mute key: \(muteKey.displayName)")
        log("wake word sensitivity: \(wakeSensitivity.title)")
        if autoCloseEnabled && autoCloseMinutes > 0 {
            log("auto-close: on, \(autoCloseDurationPhrase(autoCloseMinutes))")
        } else if autoCloseEnabled {
            log("auto-close: off (never)")
        } else {
            log("auto-close: off")
        }
    }

    func refreshStatus() {
        if SNAPSHOT == nil {
            loginItemOn = SMAppService.mainApp.status == .enabled
            accessibilityOK = AXIsProcessTrusted()
        } else {
            accessibilityOK = true
        }
    }

    // Launch at login is on by default: register unless the user turned it off in Settings.
    func applyLoginDefault() {
        guard SNAPSHOT == nil else { return }
        if d.bool(forKey: "loginItemUserDisabled") { log("launch at login: off (turned off by user)"); refreshStatus(); return }
        let st = SMAppService.mainApp.status
        // Once after the rename to Hey Grok, re-register so Login Items shows the new name.
        // Second pass: unregister, then register again on the next launch, so the entry is recreated under the new name.
        let phase = d.integer(forKey: "loginItemRenamePhase")
        if phase < 2 && !d.bool(forKey: "loginItemUserDisabled") {
            if phase == 0 && st == .enabled {
                do { try SMAppService.mainApp.unregister(); d.set(1, forKey: "loginItemRenamePhase"); log("launch at login: unregistered for rename; will register on next launch") }
                catch { log("launch at login: unregister failed: \(error.localizedDescription)") }
                refreshStatus(); return
            }
            if phase == 1 {
                do { try SMAppService.mainApp.register(); d.set(2, forKey: "loginItemRenamePhase"); log("launch at login: registered fresh as Hey Grok") }
                catch { log("launch at login: register failed: \(error.localizedDescription)") }
                refreshStatus(); return
            }
        }
        if st == .enabled { log("launch at login: on") }
        else {
            do { try SMAppService.mainApp.register(); log("launch at login: registered (was \(st.rawValue))") }
            catch { log("launch at login: register failed: \(error.localizedDescription)") }
        }
        refreshStatus()
    }

    func setLoginItem(_ on: Bool) {
        d.set(!on, forKey: "loginItemUserDisabled")
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginItemNote = ""
        } catch {
            loginItemNote = "macOS didn't allow the change: \(error.localizedDescription)"
        }
        refreshStatus()
    }
}
