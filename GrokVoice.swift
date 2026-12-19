// Grok Voice: standalone replacement for the Hammerspoon F4 -> Grok voice rule and the F5 mic mute rule.
// The Call key defaults to F4 (Spotlight) and the Mute key defaults to F5 (Dictation). Settings can assign other keys.
// Grok Voice catches those keys itself with an event tap; no Karabiner needed.
// It still listens for F18 and Cmd+Shift+0 as a fallback (what Karabiner used to send).
//   Call key (F18): from any app. Each tap, right away: bring Grok Bot to the front (launch it if needed, unhide, unminimize),
//             then press "Hang up" (red logo, VOICE OFF) or "Start voice chat" (green logo, VOICE ON).
//             A second press within 0.5 s of the last accepted press is ignored and logged.
//             Grok is never minimized or hidden, unless "Minimize Grok after hanging up" is on and the press was Hang up.
//   F5 (Cmd+Shift+0): during a call, click Mute/Unmute. The Dictation key is always swallowed, including when no call is running, so it does not open Siri. Hold (0.6 s or more) while muted, with push-to-talk on, talks while held and mutes on release. A tap while live mutes and stays muted.
//   Wake word: with the setting on, "hey Grok" starts a voice chat when none is running (same path as F4), and unmutes a muted call.
//             Listening pauses while the mic is live. On-device speech recognition only.
//             "Hey" and "Grok" match as soon as both have been heard, even in separate partials.
//             Sensitivity (Low / Normal / High, default Normal) boosts quiet speech for farther voices.
//   Auto-close: end an idle voice chat after 1, 5, 10, 15, 30, 45 or 60 minutes (default 15). Never, or the switch off, does nothing.
//
// Flags: --dry              find buttons and log them but do not press or move windows
//        --probe            find and log buttons, then exit (no hotkey registered)
//        --snapshot <dir>   render overlays, settings, tour and menu PNGs to <dir> and exit (nothing shown, no hotkey)
//        --snapshot-prefs <suite>  use a separate defaults suite for snapshots

import AppKit
import Speech
import AVFoundation
import CoreImage
import SwiftUI
import ApplicationServices
import Carbon.HIToolbox
import CoreAudio
import ServiceManagement

let args = CommandLine.arguments
let DRY = args.contains("--dry")
let PROBE = args.contains("--probe")
let SNAPSHOT: String? = args.firstIndex(of: "--snapshot").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
let MICSTATE = args.contains("--micstate")   // read-only: print Grok's mic state and exit
let SNAPSHOT_PREFS: String? = args.firstIndex(of: "--snapshot-prefs").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }

let REPEAT_WINDOW = 0.5
let VOICE_DELAY_RUNNING = 0.15
let VOICE_DELAY_LAUNCH = 0.6
let OVERLAY_SECONDS = 1.6
let MIC_OVERLAY_SECONDS = 1.2
let PTT_RELEASE_SECONDS = 0.6
let PTT_HOLD = 0.6   // a normal tap is about 0.25–0.4 s; 0.3 s treated those taps as holds
let MINIMIZE_DELAY = 0.3
let UNMUTE_VOLUME: Float32 = 0.75   // same default Hammerspoon restores to

let GREEN = NSColor(srgbRed: 0.13, green: 0.77, blue: 0.37, alpha: 1)
let RED = NSColor(srgbRed: 0.90, green: 0.20, blue: 0.20, alpha: 1)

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

// MARK: - Logging

let logURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/GrokVoice.log")

func log(_ msg: String) {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    let line = "\(f.string(from: Date())) \(msg)\n"
    if SNAPSHOT != nil { return }
    FileHandle.standardError.write(line.data(using: .utf8)!)
    if let h = try? FileHandle(forWritingTo: logURL) {
        h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
    } else {
        try? line.write(to: logURL, atomically: true, encoding: .utf8)
    }
}

// MARK: - Assigned hotkeys
// Call key defaults to F4, mute key defaults to F5. Either can be changed in Settings.
// A stored key is a key code plus Command/Control/Option/Shift. F4 also matches the Spotlight
// key (177), and F5 also matches the Dictation key (176), same as before this setting existed.

// Only Command, Control, Option, and Shift are chord modifiers.
// Arrow keys also set the numeric-pad and function flags on macOS. Those bits stay out of this mask
// so a stored plain arrow matches the flags the event tap actually sees.
let HOTKEY_CHORD_MASK: UInt64 = CGEventFlags.maskCommand.rawValue
    | CGEventFlags.maskControl.rawValue
    | CGEventFlags.maskAlternate.rawValue
    | CGEventFlags.maskShift.rawValue

let KEY_SPOTLIGHT: Int64 = 177
let KEY_DICTATION: Int64 = 176
let KEY_F4: Int64 = 118
let KEY_F5: Int64 = 96
let KEY_ESCAPE: Int64 = 53

let FUNCTION_KEY_CODES: Set<Int64> = [
    122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111,
    105, 107, 113, 106, 64, 79, 80, 90,
    KEY_SPOTLIGHT, KEY_DICTATION
]

let MODIFIER_KEY_CODES: Set<Int64> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

// Plain arrows and Tab may be assigned with no modifier. Other ordinary keys still need a chord.
let PLAIN_NAV_KEY_CODES: Set<Int64> = [48, 123, 124, 125, 126]   // Tab, Left, Right, Down, Up

let HOTKEY_ASSIGN_HINT = "Press a function key, an arrow key, Tab, or a key with Command, Control, Option, or Shift."

struct AssignedHotkey: Equatable {
    var keyCode: Int64
    var modifiers: UInt64

    static let defaultCall = AssignedHotkey(keyCode: KEY_F4, modifiers: 0)
    static let defaultMute = AssignedHotkey(keyCode: KEY_F5, modifiers: 0)

    var isDefaultCall: Bool { modifiers == 0 && (keyCode == KEY_F4 || keyCode == KEY_SPOTLIGHT) }
    var isDefaultMute: Bool { modifiers == 0 && (keyCode == KEY_F5 || keyCode == KEY_DICTATION) }

    // Codes this assignment listens for. Default F4/F5 keep both the media-key and plain-key forms.
    var matchCodes: Set<Int64> {
        if isDefaultCall { return [KEY_F4, KEY_SPOTLIGHT] }
        if isDefaultMute { return [KEY_F5, KEY_DICTATION] }
        if keyCode == KEY_F4 || keyCode == KEY_SPOTLIGHT { return [KEY_F4, KEY_SPOTLIGHT] }
        if keyCode == KEY_F5 || keyCode == KEY_DICTATION { return [KEY_F5, KEY_DICTATION] }
        return [keyCode]
    }

    func matches(code: Int64, flags: CGEventFlags) -> Bool {
        let chord = flags.rawValue & HOTKEY_CHORD_MASK
        if isDefaultCall {
            if code == KEY_SPOTLIGHT { return true }
            let plain: CGEventFlags = [.maskSecondaryFn, .maskCommand, .maskControl, .maskAlternate, .maskShift]
            return code == KEY_F4 && flags.intersection(plain).isEmpty
        }
        if isDefaultMute {
            if code == KEY_DICTATION { return true }
            let plain: CGEventFlags = [.maskSecondaryFn, .maskCommand, .maskControl, .maskAlternate, .maskShift]
            return code == KEY_F5 && flags.intersection(plain).isEmpty
        }
        guard matchCodes.contains(code) else { return false }
        return chord == modifiers
    }

    // True when some press could match both assignments.
    func overlaps(_ other: AssignedHotkey) -> Bool {
        if isDefaultCall && other.isDefaultCall { return true }
        if isDefaultMute && other.isDefaultMute { return true }
        let shared = matchCodes.intersection(other.matchCodes)
        guard !shared.isEmpty else { return false }
        // Default F4 matches the Spotlight key even when modifiers are held, and default F5 does the same
        // for the Dictation key. Any assignment that uses those codes collides with that default.
        if isDefaultCall || other.isDefaultCall || isDefaultMute || other.isDefaultMute { return true }
        return modifiers == other.modifiers
    }

    var displayName: String {
        if isDefaultCall { return "F4" }
        if isDefaultMute { return "F5" }
        var parts: [String] = []
        if modifiers & CGEventFlags.maskControl.rawValue != 0 { parts.append("Control") }
        if modifiers & CGEventFlags.maskAlternate.rawValue != 0 { parts.append("Option") }
        if modifiers & CGEventFlags.maskShift.rawValue != 0 { parts.append("Shift") }
        if modifiers & CGEventFlags.maskCommand.rawValue != 0 { parts.append("Command") }
        parts.append(hotkeyKeyName(keyCode))
        return parts.joined(separator: "+")
    }
}

func hotkeyKeyName(_ code: Int64) -> String {
    switch code {
    case KEY_SPOTLIGHT, KEY_F4: return "F4"
    case KEY_DICTATION, KEY_F5: return "F5"
    case 122: return "F1"
    case 120: return "F2"
    case 99: return "F3"
    case 97: return "F6"
    case 98: return "F7"
    case 100: return "F8"
    case 101: return "F9"
    case 109: return "F10"
    case 103: return "F11"
    case 111: return "F12"
    case 105: return "F13"
    case 107: return "F14"
    case 113: return "F15"
    case 106: return "F16"
    case 64: return "F17"
    case 79: return "F18"
    case 80: return "F19"
    case 90: return "F20"
    case 49: return "Space"
    case 36: return "Return"
    case 48: return "Tab"
    case 51: return "Delete"
    case 53: return "Escape"
    case 123: return "Left"
    case 124: return "Right"
    case 125: return "Down"
    case 126: return "Up"
    case 0: return "A"
    case 11: return "B"
    case 8: return "C"
    case 2: return "D"
    case 14: return "E"
    case 3: return "F"
    case 5: return "G"
    case 4: return "H"
    case 34: return "I"
    case 38: return "J"
    case 40: return "K"
    case 37: return "L"
    case 46: return "M"
    case 45: return "N"
    case 31: return "O"
    case 35: return "P"
    case 12: return "Q"
    case 15: return "R"
    case 1: return "S"
    case 17: return "T"
    case 32: return "U"
    case 9: return "V"
    case 13: return "W"
    case 7: return "X"
    case 16: return "Y"
    case 6: return "Z"
    case 29: return "0"
    case 18: return "1"
    case 19: return "2"
    case 20: return "3"
    case 21: return "4"
    case 23: return "5"
    case 22: return "6"
    case 26: return "7"
    case 28: return "8"
    case 25: return "9"
    default: return "Key \(code)"
    }
}

func normalizedHotkey(code: Int64, flags: CGEventFlags) -> AssignedHotkey {
    var stored = code
    if code == KEY_SPOTLIGHT { stored = KEY_F4 }
    if code == KEY_DICTATION { stored = KEY_F5 }
    return AssignedHotkey(keyCode: stored, modifiers: flags.rawValue & HOTKEY_CHORD_MASK)
}

func hotkeyRecordRejectReason(code: Int64, flags: CGEventFlags) -> String? {
    if MODIFIER_KEY_CODES.contains(code) { return nil }   // still waiting for the real key
    if code == KEY_ESCAPE { return nil }
    let chord = flags.rawValue & HOTKEY_CHORD_MASK
    if FUNCTION_KEY_CODES.contains(code) { return nil }
    if PLAIN_NAV_KEY_CODES.contains(code) { return nil }
    if chord != 0 { return nil }
    return HOTKEY_ASSIGN_HINT
}

// Shown under a Call or Mute key box while a plain arrow or Tab is assigned.
// The wording follows the event tap: a caught Call key is swallowed whenever Hey Grok catches it.
// A caught Mute key is swallowed only during a Grok call; with no call it is passed through.
func plainNavKeyWarning(slot: String, key: AssignedHotkey, enabled: Bool, allowInOtherApps: Bool) -> String? {
    guard key.modifiers == 0 && PLAIN_NAV_KEY_CODES.contains(key.keyCode) else { return nil }
    if !enabled {
        return "Heads up: this key is switched off, so it still does its normal job."
    }
    if slot == "mute" {
        if allowInOtherApps {
            return "Heads up: during a Grok call, this key stops working normally in every app. With no call, it still does its normal job."
        }
        return "Heads up: during a Grok call, this key is caught when Grok Bot or Hey Grok is in front, and won't do its normal job there. With no call, and in other apps, it keeps its normal job."
    }
    if allowInOtherApps {
        return "Heads up: while Hey Grok is running, this key stops working normally in every app."
    }
    return "Heads up: while Hey Grok is running, this key is caught when Grok Bot or Hey Grok is in front, and won't do its normal job there. In other apps it keeps its normal job."
}

// While Settings is recording, the event tap hands the next key here instead of running Call or Mute.
final class HotkeyCapture {
    static let shared = HotkeyCapture()
    var slot: String?   // "call" or "mute"
    var isRecording: Bool { slot != nil }

    var localMonitor: Any?

    func begin(_ slot: String) {
        self.slot = slot
        Settings.shared.recordingSlot = slot
        Settings.shared.hotkeyAssignNote = HOTKEY_ASSIGN_HINT + " Escape cancels."
        installLocalMonitor()
        log("hotkey: recording \(slot) key")
    }

    func cancel() {
        guard slot != nil else { return }
        slot = nil
        Settings.shared.recordingSlot = nil
        Settings.shared.hotkeyAssignNote = ""
        removeLocalMonitor()
        log("hotkey: recording cancelled")
    }

    // Used when the event tap is off, so the Settings field can still hear the next key.
    func installLocalMonitor() {
        guard localMonitor == nil else { return }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            guard HotkeyCapture.shared.isRecording else { return event }
            if event.isARepeat { return nil }
            let code = Int64(event.keyCode)
            let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
            HotkeyCapture.shared.consider(code: code, flags: flags)
            return nil
        }
    }

    func removeLocalMonitor() {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        localMonitor = nil
    }

    func consider(code: Int64, flags: CGEventFlags) {
        guard let slot else { return }
        if MODIFIER_KEY_CODES.contains(code) { return }
        if code == KEY_ESCAPE { cancel(); return }
        if let reason = hotkeyRecordRejectReason(code: code, flags: flags) {
            Settings.shared.hotkeyAssignNote = reason
            log("hotkey: rejected keyCode \(code)")
            return
        }
        let key = normalizedHotkey(code: code, flags: flags)
        let ok = slot == "call" ? Settings.shared.assignCallKey(key) : Settings.shared.assignMuteKey(key)
        if ok {
            self.slot = nil
            Settings.shared.recordingSlot = nil
            removeLocalMonitor()
        }
    }
}

// MARK: - Settings (UserDefaults)

final class Settings: ObservableObject {
    static let shared = Settings()
    let d: UserDefaults

    // Opt-in: raw F4/F5 keys act as Grok hotkeys only when this is on (off by default).
    @Published var useF4F5PrimaryHotkeys: Bool { didSet { d.set(useF4F5PrimaryHotkeys, forKey: "useF4F5PrimaryHotkeys") } }
    @Published var f4F5WarningConfirmed: Bool { didSet { d.set(f4F5WarningConfirmed, forKey: "f4F5WarningConfirmed") } }
    @Published var showF4F5Warning = false
    @Published var f4Enabled: Bool { didSet { d.set(f4Enabled, forKey: "f4Enabled"); Hotkeys.shared.apply() } }
    @Published var f5Enabled: Bool { didSet { d.set(f5Enabled, forKey: "f5Enabled"); Hotkeys.shared.apply() } }
    @Published var callKey: AssignedHotkey {
        didSet {
            d.set(Int(callKey.keyCode), forKey: "callKeyCode")
            d.set(Int(bitPattern: UInt(callKey.modifiers)), forKey: "callKeyMods")
            if oldValue != callKey { log("call key: \(callKey.displayName)") }
        }
    }
    @Published var muteKey: AssignedHotkey {
        didSet {
            d.set(Int(muteKey.keyCode), forKey: "muteKeyCode")
            d.set(Int(bitPattern: UInt(muteKey.modifiers)), forKey: "muteKeyMods")
            if oldValue != muteKey { log("mute key: \(muteKey.displayName)") }
        }
    }
    @Published var recordingSlot: String? = nil
    @Published var hotkeyAssignNote = ""
    @Published var pttEnabled: Bool { didSet { d.set(pttEnabled, forKey: "pttEnabled") } }
    @Published var overlaysEnabled: Bool { didSet { d.set(overlaysEnabled, forKey: "overlaysEnabled") } }
    @Published var minimizeAfterHangUp: Bool { didSet { d.set(minimizeAfterHangUp, forKey: "minimizeAfterHangUp") } }
    @Published var startVoiceWhenF4Opens: Bool { didSet { d.set(startVoiceWhenF4Opens, forKey: "startVoiceWhenF4Opens") } }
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
        d.register(defaults: ["useF4F5PrimaryHotkeys": false, "f4F5WarningConfirmed": false,
                              "f4Enabled": true, "f5Enabled": true, "pttEnabled": true,
                              "overlaysEnabled": true, "minimizeAfterHangUp": false,
                              "startVoiceWhenF4Opens": true, "wakeWordEnabled": true,
                              "autoCloseEnabled": true, "autoCloseMinutes": 15,
                              "wakeSensitivity": "normal",
                              "overlayScale": 1.0,
                              "callKeyCode": Int(KEY_F4), "callKeyMods": 0,
                              "muteKeyCode": Int(KEY_F5), "muteKeyMods": 0])
        useF4F5PrimaryHotkeys = d.bool(forKey: "useF4F5PrimaryHotkeys")
        f4F5WarningConfirmed = d.bool(forKey: "f4F5WarningConfirmed")
        f4Enabled = d.bool(forKey: "f4Enabled")
        f5Enabled = d.bool(forKey: "f5Enabled")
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
        startVoiceWhenF4Opens = d.bool(forKey: "startVoiceWhenF4Opens")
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

    // Turning the F4/F5 opt-in on asks for the one-time warning first; turning it off applies right away.
    func setF4F5Primary(_ on: Bool) {
        if !on {
            if useF4F5PrimaryHotkeys { useF4F5PrimaryHotkeys = false; log("F4 & F5 primary hotkeys: off (F4/F5 pass through)") }
            showF4F5Warning = false
            return
        }
        if useF4F5PrimaryHotkeys { return }
        if f4F5WarningConfirmed {
            useF4F5PrimaryHotkeys = true
            log("F4 & F5 primary hotkeys: on")
        } else {
            showF4F5Warning = true
            log("F4 & F5 primary hotkeys: showing one-time warning")
        }
    }

    func confirmF4F5Warning() {
        f4F5WarningConfirmed = true
        useF4F5PrimaryHotkeys = true
        showF4F5Warning = false
        log("F4 & F5 primary hotkeys: warning confirmed, on")
    }

    func cancelF4F5Warning() {
        showF4F5Warning = false
        log("F4 & F5 primary hotkeys: warning cancelled, stays off")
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

    // Restores overlay size, the F4 "start voice" option, auto-close (on, 15 minutes), wake sensitivity (Normal), and the default Call and Mute keys.
    func resetDisplayDefaults() {
        startVoiceWhenF4Opens = true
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
        if false && st == .enabled && !d.bool(forKey: "loginItemRenamedHeyGrok") {
            do {
                try SMAppService.mainApp.unregister()
                try SMAppService.mainApp.register()
                d.set(true, forKey: "loginItemRenamedHeyGrok")
                log("launch at login: re-registered after rename")
            } catch { log("launch at login: re-register failed: \(error.localizedDescription)") }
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

// MARK: - Microphone (CoreAudio, default input device)

func defaultInputDevice() -> AudioDeviceID? {
    var id = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                          mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
    let st = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
    return st == noErr && id != 0 ? id : nil
}

func inputAddr(_ selector: AudioObjectPropertySelector, _ element: AudioObjectPropertyElement) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeInput, mElement: element)
}

func getUInt32(_ dev: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ element: AudioObjectPropertyElement) -> UInt32? {
    var addr = inputAddr(selector, element)
    guard AudioObjectHasProperty(dev, &addr) else { return nil }
    var v: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    return AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &v) == noErr ? v : nil
}

func getFloat(_ dev: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ element: AudioObjectPropertyElement) -> Float32? {
    var addr = inputAddr(selector, element)
    guard AudioObjectHasProperty(dev, &addr) else { return nil }
    var v: Float32 = 0
    var size = UInt32(MemoryLayout<Float32>.size)
    return AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &v) == noErr ? v : nil
}

func setUInt32(_ dev: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ element: AudioObjectPropertyElement, _ value: UInt32) {
    var addr = inputAddr(selector, element)
    guard AudioObjectHasProperty(dev, &addr) else { return }
    var settable: DarwinBoolean = false
    guard AudioObjectIsPropertySettable(dev, &addr, &settable) == noErr, settable.boolValue else { return }
    var v = value
    AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v)
}

func setFloat(_ dev: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ element: AudioObjectPropertyElement, _ value: Float32) {
    var addr = inputAddr(selector, element)
    guard AudioObjectHasProperty(dev, &addr) else { return }
    var settable: DarwinBoolean = false
    guard AudioObjectIsPropertySettable(dev, &addr, &settable) == noErr, settable.boolValue else { return }
    var v = value
    AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
}

func inputVolume(_ dev: AudioDeviceID) -> Float32? {
    if let v = getFloat(dev, kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyElementMain) { return v }
    let chans = [1, 2].compactMap { getFloat(dev, kAudioDevicePropertyVolumeScalar, AudioObjectPropertyElement($0)) }
    return chans.isEmpty ? nil : chans.max()
}

func isMuted(_ dev: AudioDeviceID) -> Bool {
    if let m = getUInt32(dev, kAudioDevicePropertyMute, kAudioObjectPropertyElementMain) { return m != 0 }
    return (inputVolume(dev) ?? 0) < 0.01
}

// Hammerspoon savedVolume: remember the level from before muting, restore it when unmuting.
var savedVolume: Float32 = UNMUTE_VOLUME

func setInputVolume(_ dev: AudioDeviceID, _ v: Float32) {
    if getFloat(dev, kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyElementMain) != nil {
        setFloat(dev, kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyElementMain, v)
    } else {
        for ch in [1, 2] { setFloat(dev, kAudioDevicePropertyVolumeScalar, AudioObjectPropertyElement(ch), v) }
    }
}

func setMuted(_ dev: AudioDeviceID, _ mute: Bool) {
    setUInt32(dev, kAudioDevicePropertyMute, kAudioObjectPropertyElementMain, mute ? 1 : 0)
    if mute {
        if let v = inputVolume(dev), v > 0.01 { savedVolume = v }
        setInputVolume(dev, 0)
    } else {
        setInputVolume(dev, savedVolume)
    }
}

func unmuteMicIfMuted() {
    guard let dev = defaultInputDevice() else { log("  no input device"); return }
    guard isMuted(dev) else { return }
    setMuted(dev, false)
    log("  mic was muted; unmuted, volume \(Int(savedVolume * 100))")
}

// MARK: - Overlay windows

func badgeScreenFrame() -> NSRect { (NSScreen.main ?? NSScreen.screens[0]).visibleFrame }

func makeOverlayPanel(_ rect: NSRect) -> NSPanel {
    let p = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = false
    p.level = .screenSaver
    p.ignoresMouseEvents = true
    p.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary]
    p.isReleasedWhenClosed = false
    return p
}

// Flash overlay: bottom-right corner of the visible screen area, inset 20 pt.
func overlayRect(_ w: CGFloat, _ h: CGFloat) -> NSRect {
    let f = badgeScreenFrame()
    return clampToVisible(NSRect(x: f.maxX - 20 - w, y: f.minY + 20, width: w, height: h))
}

// Flash overlays: stay inside the visible area, clear of the Dock and menu bar.
func clampToVisible(_ r: NSRect) -> NSRect {
    let f = badgeScreenFrame()
    var o = r
    o.origin.x = min(max(o.origin.x, f.minX), max(f.minX, f.maxX - o.width))
    o.origin.y = min(max(o.origin.y, f.minY), max(f.minY, f.maxY - o.height))
    return o
}

// Scales a fixed-size overlay view (drawn at 340x300) to the overlay size setting.
func scaledOverlay(_ view: NSView) -> NSView {
    let base = view.frame.size
    let f = badgeScreenFrame()
    var scale = CGFloat(Settings.shared.overlayScale)
    scale = min(scale, f.height * 0.8 / base.height, (f.width - 8) / base.width)
    if abs(scale - 1) < 0.001 { return view }
    view.bounds = NSRect(origin: .zero, size: base)
    let holder = NSView(frame: NSRect(x: 0, y: 0, width: base.width * scale, height: base.height * scale))
    view.frame = holder.bounds
    view.autoresizingMask = [.width, .height]
    holder.addSubview(view)
    return holder
}

func centeredRect(_ w: CGFloat, _ h: CGFloat) -> NSRect {
    let f = (NSScreen.main ?? NSScreen.screens[0]).frame
    return NSRect(x: f.midX - w / 2, y: f.midY - h / 2, width: w, height: h)
}

func pngData(_ view: NSView) -> Data? {
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
    view.cacheDisplay(in: view.bounds, to: rep)
    return rep.representation(using: .png, properties: [:])
}

// Grok Bot app logo: green + VOICE ON, red + VOICE OFF. Same layout as showGrokState() in the live init.lua.
final class BotLogoView: NSView {
    var on = true
    override var isFlipped: Bool { true }

    static func logo(on: Bool) -> NSImage? {
        let name = on ? "grok-logo-green" : "grok-logo-red"
        guard let url = Bundle.main.url(forResource: name, withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }

    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width
        let col = on ? GREEN : RED
        NSColor.black.withAlphaComponent(0.82).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 28, yRadius: 28).fill()
        if let img = BotLogoView.logo(on: on) {
            let box = NSRect(x: (w - 180) / 2, y: 26, width: 180, height: 180)
            let size = img.size
            var dest = box
            if size.width > 0 && size.height > 0 {
                let scale = min(box.width / size.width, box.height / size.height)
                let dw = size.width * scale, dh = size.height * scale
                dest = NSRect(x: box.midX - dw / 2, y: box.midY - dh / 2, width: dw, height: dh)
            }
            img.draw(in: dest, from: .zero, operation: .sourceOver, fraction: 1,
                     respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
        }
        let style = NSMutableParagraphStyle(); style.alignment = .center
        let text = NSAttributedString(string: on ? "VOICE ON" : "VOICE OFF", attributes: [
            .font: NSFont.boldSystemFont(ofSize: 40), .foregroundColor: col, .paragraphStyle: style])
        text.draw(in: NSRect(x: 0, y: 222, width: w, height: 60))
    }
}

// F5 mic overlay, laid out like the F4 VOICE ON/OFF overlay (BotLogoView): 340x300 dark panel,
// Grok face 180x180 on top, bold 40 pt text below.
// LIVE and PUSH TO TALK: green face, green text. MUTED: red face, red text.
final class MicOverlayView: NSView {
    var muted = false
    var sublabel: String? = nil
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width
        let col = muted ? RED : GREEN
        NSColor.black.withAlphaComponent(0.82).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 28, yRadius: 28).fill()
        if let img = BotLogoView.logo(on: !muted) {
            let box = NSRect(x: (w - 180) / 2, y: 26, width: 180, height: 180)
            let size = img.size
            var dest = box
            if size.width > 0 && size.height > 0 {
                let scale = min(box.width / size.width, box.height / size.height)
                let dw = size.width * scale, dh = size.height * scale
                dest = NSRect(x: box.midX - dw / 2, y: box.midY - dh / 2, width: dw, height: dh)
            }
            img.draw(in: dest, from: .zero, operation: .sourceOver, fraction: 1,
                     respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
        }
        let style = NSMutableParagraphStyle(); style.alignment = .center
        let label = muted ? "MUTED" : (sublabel ?? "LIVE")
        NSAttributedString(string: label, attributes: [
            .font: NSFont.boldSystemFont(ofSize: 40), .foregroundColor: col, .paragraphStyle: style])
            .draw(in: NSRect(x: 0, y: 222, width: w, height: 60))
    }
}

final class Overlay {
    var panel: NSPanel?
    var hideWork: DispatchWorkItem?

    static weak var current: Overlay?

    static func repositionCurrent() { current?.reposition() }

    func reposition() {
        guard let p = panel, p.isVisible, let v = p.contentView else { return }
        p.setFrame(overlayRect(v.frame.width, v.frame.height), display: true)
    }

    private func present(_ raw: NSView, fade: Bool, after: TimeInterval?) {
        Overlay.current = self
        hideWork?.cancel()
        panel?.orderOut(nil)
        let view = scaledOverlay(raw)
        let p = makeOverlayPanel(overlayRect(view.frame.width, view.frame.height))
        p.contentView = view
        p.alphaValue = 1
        p.orderFrontRegardless()
        panel = p
        guard let after else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let p = self.panel else { return }
            if fade {
                NSAnimationContext.runAnimationGroup({ ctx in ctx.duration = 0.3; p.animator().alphaValue = 0 },
                                                     completionHandler: { p.orderOut(nil) })
            } else {
                p.orderOut(nil)
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + after, execute: work)
    }

    func showGrok(on: Bool) {
        guard Settings.shared.overlaysEnabled else { hide(); return }
        let v = BotLogoView(frame: NSRect(x: 0, y: 0, width: 340, height: 300))
        v.on = on
        present(v, fade: false, after: OVERLAY_SECONDS)
    }

    func showMic(muted: Bool, sublabel: String? = nil, sticky: Bool = false, seconds: TimeInterval = MIC_OVERLAY_SECONDS) {
        guard Settings.shared.overlaysEnabled else { hide(); return }
        let v = MicOverlayView(frame: NSRect(x: 0, y: 0, width: 340, height: 300))
        v.muted = muted
        v.sublabel = sublabel
        present(v, fade: true, after: sticky ? nil : seconds)
    }

    func hide() {
        hideWork?.cancel()
        panel?.orderOut(nil)
    }
}


// MARK: - Grok Live badge

// Small round badge: Grok face inside a circle, green when the mic is live, red when muted.
final class LiveBadgeView: NSView {
    var muted = false
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let d = min(bounds.width, bounds.height)
        let col = muted ? RED : GREEN
        let ring = max(2, d * 0.09)
        let outer = NSRect(x: (bounds.width - d) / 2, y: (bounds.height - d) / 2, width: d, height: d).insetBy(dx: ring / 2, dy: ring / 2)
        NSColor.black.withAlphaComponent(0.85).setFill()
        NSBezierPath(ovalIn: outer).fill()
        col.withAlphaComponent(0.22).setFill()
        NSBezierPath(ovalIn: outer).fill()
        col.setStroke()
        let path = NSBezierPath(ovalIn: outer)
        path.lineWidth = ring
        path.stroke()
        if let img = BotLogoView.logo(on: !muted) {
            let inset = d * 0.2
            let box = outer.insetBy(dx: inset, dy: inset)
            let size = img.size
            var dest = box
            if size.width > 0 && size.height > 0 {
                let sc = min(box.width / size.width, box.height / size.height)
                let dw = size.width * sc, dh = size.height * sc
                dest = NSRect(x: box.midX - dw / 2, y: box.midY - dh / 2, width: dw, height: dh)
            }
            img.draw(in: dest, from: .zero, operation: .sourceOver, fraction: 1,
                     respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
        }
    }

    func png(size: CGFloat) -> Data? {
        frame = NSRect(x: 0, y: 0, width: size, height: size)
        return pngData(self)
    }
}

enum CallState { case none, live, muted }

// Menu-bar item. During a call: the badge's round Grok face (green live, red muted) plus the word
// "live" or "muted" in the same color, drawn into one image so the menu bar keeps the colors.
// No call: the normal Hey Grok app icon, no word.
func menuBarCallImage(muted: Bool) -> NSImage {
    let face: CGFloat = 18
    let word = muted ? "muted" : "live"
    let col = muted ? RED : GREEN
    let font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
    let str = NSAttributedString(string: word, attributes: [.font: font, .foregroundColor: col])
    let sz = str.size()
    let w = face + 4 + ceil(sz.width) + 1
    let img = NSImage(size: NSSize(width: w, height: face), flipped: false) { r in
        let v = LiveBadgeView(frame: NSRect(x: 0, y: 0, width: face, height: face))
        v.muted = muted
        if let d = pngData(v), let faceImg = NSImage(data: d) {
            faceImg.draw(in: NSRect(x: 0, y: 0, width: face, height: face))
        }
        str.draw(at: NSPoint(x: face + 4, y: (r.height - sz.height) / 2))
        return true
    }
    img.isTemplate = false
    return img
}

func menuBarIdleImage() -> NSImage? {
    guard let icon = bundledImage("AppIconSource") else { return nil }
    let img = NSImage(size: NSSize(width: 18, height: 18))
    img.lockFocus()
    icon.draw(in: NSRect(x: 0, y: 0, width: 18, height: 18), from: .zero, operation: .sourceOver, fraction: 1)
    img.unlockFocus()
    img.isTemplate = false
    return img
}

func setMenuBarTitle(_ button: NSStatusBarButton?, state: CallState) {
    guard let button else { return }
    button.title = ""
    switch state {
    case .live: button.image = menuBarCallImage(muted: false)
    case .muted: button.image = menuBarCallImage(muted: true)
    case .none:
        if let i = menuBarIdleImage() { button.image = i } else { button.title = "GV" }
    }
    button.imagePosition = .imageOnly
    button.setAccessibilityLabel(state == .none ? "Hey Grok" : (state == .muted ? "Hey Grok, muted" : "Hey Grok, live"))
}

// Reads Grok's call state without pressing anything: "Hang up" present = call active;
// mute toggle labelled "Unmute" = mic muted, "Mute" = live.
func readCallState() -> CallState {
    guard grokBotApp() != nil else { return .none }
    guard findVoiceButton()?.label == "Hang up" else { return .none }
    if let (st, _) = readGrokMic(), st == .muted { return .muted }
    return .live
}

final class LiveBadge {
    static let shared = LiveBadge()
    var timer: Timer?
    var state: CallState = .none
    weak var statusButton: NSStatusBarButton?
    var lastMenuState: CallState = .none
    var menuNeedsRefresh = true

    func start() {
        timer?.invalidate()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        poll()
    }

    func poll() {
        // Only walk Grok's tree while Grok Bot is running; read-only.
        apply(grokBotApp() == nil ? .none : readCallState())
    }

    func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.poll() }
    }

    func apply(_ s: CallState) {
        let prev = state
        state = s
        let label = s == .muted ? "Muted" : "Grok Live"
        statusButton?.toolTip = s == .none ? "Hey Grok" : label
        if let b = statusButton, s != lastMenuState || b.image == nil || menuNeedsRefresh {
            lastMenuState = s
            menuNeedsRefresh = false
            setMenuBarTitle(b, state: s)
        }
        if prev != s && prev != .none && s != .none {
            AudioChatIdle.shared.noteInteraction(s == .muted ? "mic muted" : "mic unmuted")
        }
        WakeWord.shared.update()
    }

}

// MARK: - Grok Bot accessibility

func grokBotApp() -> NSRunningApplication? {
    NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.anysphere.sand" && !$0.isTerminated }
        ?? NSWorkspace.shared.runningApplications.first { $0.localizedName == "Grok Bot" && !$0.isTerminated }
}

func axString(_ el: AXUIElement, _ attr: String) -> String? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success, let v else { return nil }
    return v as? String
}

func axChildren(_ el: AXUIElement) -> [AXUIElement] {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &v) == .success, let arr = v as? [AXUIElement] else { return [] }
    return arr
}

func axWindows(_ appEl: AXUIElement) -> [AXUIElement] {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &v) == .success, let arr = v as? [AXUIElement] else { return [] }
    return arr
}

func axBool(_ el: AXUIElement, _ attr: String) -> Bool {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success, let n = v as? Bool else { return false }
    return n
}

func grokRoot() -> AXUIElement? {
    guard let app = grokBotApp() else { return nil }
    let root = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    return root
}

func grokAppURL() -> URL? {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anysphere.sand")
        ?? (FileManager.default.fileExists(atPath: "/Applications/Grok Bot.app") ? URL(fileURLWithPath: "/Applications/Grok Bot.app") : nil)
}

// Ask a running app to open its window again (it may be hidden, on another Space, or running with no window).
func reopenRunningApp(_ app: NSRunningApplication) {
    var pid = app.processIdentifier
    var target = AEDesc()
    guard AECreateDesc(typeKernelProcessID, &pid, MemoryLayout<pid_t>.size, &target) == noErr else { return }
    defer { AEDisposeDesc(&target) }
    var event = AppleEvent()
    guard AECreateAppleEvent(kCoreEventClass, kAEReopenApplication, &target, AEReturnID(kAutoGenerateReturnID), AETransactionID(kAnyTransactionID), &event) == noErr else { return }
    defer { AEDisposeDesc(&event) }
    AESendMessage(&event, nil, AESendMode(kAENoReply), kAEDefaultTimeout)
}

func activateGrokApplication() {
    guard let url = grokAppURL() else { log("  Grok Bot.app not found"); return }
    let cfg = NSWorkspace.OpenConfiguration()
    cfg.activates = true
    NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, err in
        if let err { log("  activate Grok failed: \(err.localizedDescription)") }
    }
}

var lastGrokReveal = Date.distantPast
var grokReopenAttempted = false

// Unhide, raise every window, and if there is no window, reopen the app so Start voice chat can be found
// even when Grok is behind another app, minimized, hidden, or on another Space.
func revealGrokUI(reason: String) {
    guard let app = grokBotApp() else { return }
    lastGrokReveal = Date()
    let hidden = app.isHidden
    if hidden { app.unhide() }
    let root = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    let windows = axWindows(root)
    if windows.isEmpty {
        if !grokReopenAttempted {
            grokReopenAttempted = true
            log("  Grok has no window (\(reason)); reopening it")
            reopenRunningApp(app)
            activateGrokApplication()
        }
        return
    }
    let minimized = windows.filter { axBool($0, kAXMinimizedAttribute as String) }
    // Raising a window that is already visible steals key focus from Electron and the
    // Start button then ignores AXPress. 1.1 only activated; raise only if we have to.
    if hidden || !minimized.isEmpty {
        log("  bringing Grok forward (\(reason), hidden=\(hidden), minimized=\(minimized.count))")
        AXUIElementSetAttributeValue(root, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        let raise = hidden ? windows : minimized
        for w in raise {
            AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
        }
        app.activate(options: [.activateAllWindows])
    } else if !grokIsFrontmost() {
        if reason == "voice" { log("  Grok is visible behind another app, activating without raising") }
        app.activate(options: [.activateAllWindows])
    } else if reason == "voice" {
        log("  Grok already in front, not raising")
    }
}

// Bring Grok Bot forward: launch if needed, otherwise reveal the window it already has.
func bringGrokForward() -> Bool {
    if DRY { log("  (dry) would bring Grok Bot forward"); return grokBotApp() != nil }
    if grokBotApp() != nil {
        revealGrokUI(reason: "voice")
        return true
    }
    guard let url = grokAppURL() else { log("  Grok Bot.app not found"); return false }
    let cfg = NSWorkspace.OpenConfiguration()
    cfg.activates = true
    NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, err in
        if let err { log("  launch failed: \(err.localizedDescription)") }
    }
    return false
}

func minimizeGrokWindows() {
    if DRY { log("  (dry) would minimize Grok Bot"); return }
    guard let root = grokRoot() else { return }
    var n = 0
    for w in axWindows(root) where !axBool(w, kAXMinimizedAttribute as String) {
        if AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success { n += 1 }
    }
    log("  minimized Grok Bot windows: \(n)")
}

struct ButtonHit { let el: AXUIElement; let label: String }

// Only these two exact button names are ever pressed. "Hang up" wins over "Start voice chat".
func findVoiceButton() -> ButtonHit? {
    guard let root = grokRoot() else { return nil }
    var hang: AXUIElement?, start: AXUIElement?
    var n = 0
    func walk(_ el: AXUIElement, _ depth: Int) {
        if hang != nil || depth > 40 || n > 4000 { return }
        n += 1
        if axString(el, kAXRoleAttribute) == kAXButtonRole {
            let desc = axString(el, kAXDescriptionAttribute)
            let title = axString(el, kAXTitleAttribute)
            if desc == "Hang up" || title == "Hang up" { hang = el; return }
            if (desc == "Start voice chat" || title == "Start voice chat") && start == nil { start = el }
        }
        for c in axChildren(el) { walk(c, depth + 1) }
    }
    walk(root, 0)
    if hang == nil && start == nil {
        n = 0
        for w in axWindows(root) {
            walk(w, 1)
            if hang != nil { break }
        }
    }
    if let hang { return ButtonHit(el: hang, label: "Hang up") }
    if let start { return ButtonHit(el: start, label: "Start voice chat") }
    return nil
}

@discardableResult
func press(_ el: AXUIElement) -> Bool {
    if DRY { log("  (dry) not pressed"); return true }
    let r = AXUIElementPerformAction(el, kAXPressAction as CFString)
    if r != .success { log("  AXPress failed: \(r.rawValue)"); return false }
    return true
}

func focusedWindowLabel() -> String {
    guard let app = NSWorkspace.shared.frontmostApplication else { return "none" }
    let root = AXUIElementCreateApplication(app.processIdentifier)
    var ref: CFTypeRef?
    guard AXUIElementCopyAttributeValue(root, kAXFocusedWindowAttribute as CFString, &ref) == .success, let ref else { return "none" }
    guard CFGetTypeID(ref) == AXUIElementGetTypeID() else { return "none" }
    let win = ref as! AXUIElement
    let title = (axString(win, kAXTitleAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return title.isEmpty ? "(untitled)" : title
}

func axCGPoint(_ el: AXUIElement, _ attr: String) -> CGPoint? {
    var ref: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, attr as CFString, &ref) == .success, let ref else { return nil }
    guard CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
    let value = ref as! AXValue
    guard AXValueGetType(value) == .cgPoint else { return nil }
    var point = CGPoint.zero
    guard AXValueGetValue(value, .cgPoint, &point) else { return nil }
    return point
}

func axCGSize(_ el: AXUIElement, _ attr: String) -> CGSize? {
    var ref: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, attr as CFString, &ref) == .success, let ref else { return nil }
    guard CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
    let value = ref as! AXValue
    guard AXValueGetType(value) == .cgSize else { return nil }
    var size = CGSize.zero
    guard AXValueGetValue(value, .cgSize, &size) else { return nil }
    return size
}

func cursorPoint() -> CGPoint? {
    CGEvent(source: nil)?.location
}

func postMouse(_ type: CGEventType, at point: CGPoint) -> Bool {
    let source = CGEventSource(stateID: .hidSystemState)
    guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left) else { return false }
    event.post(tap: .cghidEventTap)
    return true
}

// kAXPosition is already in CGEvent's global top-left coordinates. Do not flip Y.
func clickAXElementCenter(_ el: AXUIElement) -> Bool {
    guard let origin = axCGPoint(el, kAXPositionAttribute),
          let size = axCGSize(el, kAXSizeAttribute),
          size.width > 1, size.height > 1 else {
        log("  mouse click: no AX frame, not clicking")
        return false
    }
    let point = CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
    let saved = cursorPoint()
    log(String(format: "  mouse click at %.0f,%.0f (ax size %.0fx%.0f)", point.x, point.y, size.width, size.height))
    if DRY { return true }
    guard postMouse(.mouseMoved, at: point), postMouse(.leftMouseDown, at: point), postMouse(.leftMouseUp, at: point) else {
        log("  mouse click: could not create click event")
        return false
    }
    if let saved {
        _ = postMouse(.mouseMoved, at: saved)
        log(String(format: "  cursor restored to %.0f,%.0f", saved.x, saved.y))
    }
    return true
}

// A call is up once Hang up is showing, or the in-call mic button exists, even if the
// Start voice chat label has not flipped yet.
func voiceAppearsOn() -> Bool {
    if findVoiceButton()?.label == "Hang up" { return true }
    if findMuteToggle() != nil { return true }
    return false
}


// MARK: - Grok mic state (Accessibility)

func grokIsFrontmost() -> Bool {
    NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.anysphere.sand"
}

// F4/F5 always act while Grok Bot or Hey Grok (including its Settings window) is the front app.
func grokOrHeyGrokIsFrontmost() -> Bool {
    let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    return id == "com.anysphere.sand" || id == "com.dreyhicks.grokvoice"
}

func frontmostID() -> String {
    NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "unknown"
}

struct MuteHit { let el: AXUIElement; let label: String; let value: String; let role: String }

// Grok Bot's in-call mic toggle: an AXCheckBox (toggle button) labelled "Mute" while the mic is live
// and "Unmute" while it is muted. Only exact labels match.
func findMuteToggle() -> MuteHit? {
    guard let root = grokRoot() else { return nil }
    var found: MuteHit?
    var n = 0
    func walk(_ el: AXUIElement, _ depth: Int) {
        if found != nil || depth > 40 || n > 4000 { return }
        n += 1
        let role = axString(el, kAXRoleAttribute) ?? ""
        if role == kAXCheckBoxRole || role == kAXButtonRole {
            let desc = (axString(el, kAXDescriptionAttribute) ?? "").trimmingCharacters(in: .whitespaces)
            let title = (axString(el, kAXTitleAttribute) ?? "").trimmingCharacters(in: .whitespaces)
            // The checkbox value is empty on Grok's mic button, so Mute vs Unmute comes from
            // the title, then the description. The value is kept only for the log.
            let label = (title == "Mute" || title == "Unmute") ? title : ((desc == "Mute" || desc == "Unmute") ? desc : "")
            if !label.isEmpty {
                var v: CFTypeRef?
                var vs = ""
                if AXUIElementCopyAttributeValue(el, kAXValueAttribute as CFString, &v) == .success, let v { vs = "\(v)" }
                found = MuteHit(el: el, label: label, value: vs, role: role)
                return
            }
        }
        for c in axChildren(el) { walk(c, depth + 1) }
    }
    walk(root, 0)
    return found
}

enum GrokMicState { case live, muted }

// "Mute" = live (pressing it mutes), "Unmute" = muted. Never from the checkbox value; that reads empty.
func readGrokMic() -> (GrokMicState, MuteHit)? {
    guard let hit = findMuteToggle() else { return nil }
    return (hit.label == "Unmute" ? .muted : .live, hit)
}

func describeMic(_ r: (GrokMicState, MuteHit)?) -> String {
    guard let (st, hit) = r else { return grokBotApp() == nil ? "no mute button (Grok Bot not running)" : "no mute button found" }
    return "\(st == .muted ? "muted" : "live") (button \"\(hit.label)\", \(hit.role), value=\(hit.value))"
}

// MARK: - F4 action

let overlay = Overlay()

var f4WasFront = true
var f4PressTime = Date()
var f4FoundLogged = false
var f4InProgress = false   // true from a voice action until its result is confirmed
var voiceForcesPress = false   // wake word and auto-close always press; F4 may only bring Grok forward
var f4ColdLaunch = false
var voicePressTime = Date.distantPast
var voiceAXFallbackUsed = false
// While this is in the future and no call is up, the wake listener stays off so it does not
// take the microphone while Grok Bot is opening its own.
var wakeHoldUntil = Date.distantPast
func msSinceF4() -> String { String(format: "%.0f ms", Date().timeIntervalSince(f4PressTime) * 1000) }

func holdWakeMicForVoiceStart() {
    wakeHoldUntil = Date().addingTimeInterval(8)
    log("wake word: holding mic until the call is live or 8 s")
}

func wakeMicHeldForVoiceStart() -> Bool {
    if LiveBadge.shared.state != .none {
        wakeHoldUntil = .distantPast
        return false
    }
    if Date() >= wakeHoldUntil {
        wakeHoldUntil = .distantPast
        return false
    }
    return true
}

// Shared start/end path. F4 toggles. The wake word passes forcePress so it always starts a call.
// Auto-close passes forcePress so it always hangs up, even when "Start voice when F4 opens Grok" is off.
func startGrokVoice(reason: String = "F4 pressed", forcePress: Bool = false) {
    if f4InProgress {
        log("\(reason) ignored (previous voice action still in progress)")
        return
    }
    voiceForcesPress = forcePress
    voiceAXFallbackUsed = false
    let running = grokBotApp() != nil
    f4ColdLaunch = !running
    f4InProgress = true
    f4WasFront = running && grokIsFrontmost()
    f4PressTime = Date()
    f4FoundLogged = false
    grokReopenAttempted = false
    lastGrokTap = Date()
    log(reason + (running ? "" : " (Grok Bot not running, launching)") + (f4WasFront ? "" : " (Grok was not in front)") + (DRY ? " (dry)" : ""))
    // Reveal Grok even when it is hidden, minimized, behind another app, or on another Space, then act.
    _ = bringGrokForward()
    // A running app whose window was hidden can take longer than a launch to expose its buttons.
    waitForVoiceButton(deadline: Date().addingTimeInterval(running ? 8.0 : 20.0), firstDelay: 0)
}

func buttonEnabled(_ el: AXUIElement) -> Bool {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, kAXEnabledAttribute as CFString, &v) == .success, let v else { return true }
    return (v as? Bool) ?? true
}

// Wait until Grok's window shows "Hang up" or "Start voice chat" (after a launch this can take a few seconds),
// Grok is frontmost, and the button is enabled.
func waitForVoiceButton(deadline: Date, firstDelay: Double) {
    DispatchQueue.main.asyncAfter(deadline: .now() + firstDelay) {
        if findVoiceButton() == nil && grokBotApp() != nil && Date().timeIntervalSince(lastGrokReveal) > 0.45 {
            revealGrokUI(reason: "still no voice button")
        }
        let hit = findVoiceButton()
        let ready = hit != nil && (DRY || (grokIsFrontmost() && buttonEnabled(hit!.el)))
        guard ready, let hit else {
            if Date() < deadline { waitForVoiceButton(deadline: deadline, firstDelay: 0.05); return }
            guard let hit else {
                f4InProgress = false
                log("  target: none found, doing nothing" + (grokBotApp() == nil ? " (Grok Bot not running)" : " (Grok is running but its voice button never appeared)") + (DRY ? " (dry)" : ""))
                return
            }
            log("  Grok not frontmost or button not enabled yet, pressing anyway")
            settleThenPress(hit)
            return
        }
        if !f4FoundLogged {
            f4FoundLogged = true
            log("  button found: \(hit.label) at " + msSinceF4() + " after F4")
        }
        settleThenPress(hit)
    }
}

func settleThenPress(_ hit: ButtonHit) {
    let settle = f4WasFront ? 0.0 : 0.2
    DispatchQueue.main.asyncAfter(deadline: .now() + settle) {
        // Re-read right before pressing.
        let h = findVoiceButton() ?? hit
        if f4ColdLaunch && h.label == "Hang up" {
            log("  cold launch shows Hang up already, not pressing")
            overlay.showGrok(on: true)
            f4InProgress = false
            return
        }
        if !voiceForcesPress && !f4WasFront && !Settings.shared.startVoiceWhenF4Opens {
            log("  Grok brought forward; \"Start voice when F4 opens Grok\" is off, not pressing")
            f4InProgress = false
            LiveBadge.shared.refreshSoon()
            return
        }
        let turningOn = h.label == "Start voice chat"
        log("  target: \(h.label) -> \(turningOn ? "VOICE ON" : "VOICE OFF")" + (DRY ? " (dry)" : ""))
        log("  press context: frontmost \(frontmostID()), focused window \"\(focusedWindowLabel())\"")
        if turningOn { unmuteMicIfMuted() }
        if turningOn {
            // Electron ignores AXPress on this button. Click its center, then give the window a moment.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                let current = findVoiceButton() ?? h
                voicePressTime = Date()
                if current.label == "Start voice chat" && grokIsFrontmost() {
                    _ = clickAXElementCenter(current.el)
                } else if current.label == "Start voice chat" {
                    log("  mouse click skipped: Grok is not frontmost (\(frontmostID()))")
                } else {
                    log("  mouse click skipped: button is \(current.label)")
                }
                if DRY {
                    overlay.showGrok(on: true)
                    f4InProgress = false
                    return
                }
                verifyVoice(turningOn: true, allowRetry: false, deadline: Date().addingTimeInterval(4.0))
            }
            return
        }
        voicePressTime = Date()
        if grokBotApp()?.isHidden == true { revealGrokUI(reason: "hang up") }
        let clicked = clickAXElementCenter(h.el)
        log("  hang up click at " + msSinceF4() + " after F4" + (clicked ? "" : " (no click)"))
        if DRY {
            overlay.showGrok(on: false)
            f4InProgress = false
            return
        }
        verifyVoice(turningOn: false, allowRetry: false, deadline: Date().addingTimeInterval(3.0))
    }
}

func finishVoice(turningOn: Bool, on: Bool, confirmed: Bool) {
    let finalLabel = findVoiceButton()?.label
    log("  confirmed at " + msSinceF4() + " after F4")
    log("  result: \(finalLabel ?? "no voice button") -> \(on ? "VOICE ON" : "VOICE OFF")" + (confirmed ? "" : " (not confirmed)"))
    overlay.showGrok(on: on)
    f4InProgress = false
    LiveBadge.shared.refreshSoon()
    if !on && !turningOn && Settings.shared.minimizeAfterHangUp {
        DispatchQueue.main.asyncAfter(deadline: .now() + MINIMIZE_DELAY) { minimizeGrokWindows() }
    }
}

// After pressing, poll for the real call state. Turning on: Hang up, or the in-call mic button.
// Hanging up: "Start voice chat". A second Start press is only allowed when the first press failed
// and the call is still clearly off.
func verifyVoice(turningOn: Bool, allowRetry: Bool, deadline: Date) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
        if turningOn && voiceAppearsOn() {
            finishVoice(turningOn: true, on: true, confirmed: true)
            return
        }
        if turningOn && !voiceAXFallbackUsed && Date().timeIntervalSince(voicePressTime) >= 2.0 {
            voiceAXFallbackUsed = true
            if let btn = findVoiceButton(), btn.label == "Start voice chat", findMuteToggle() == nil {
                log("  click did not flip the button, AXPress fallback")
                log("  press context: frontmost \(frontmostID()), focused window \"\(focusedWindowLabel())\"")
                let ok = press(btn.el)
                log("  AXPress \"Start voice chat\"" + (ok ? "" : " failed"))
            }
        }
        if !turningOn && !voiceAXFallbackUsed && Date().timeIntervalSince(voicePressTime) >= 1.0 {
            voiceAXFallbackUsed = true
            if let btn = findVoiceButton(), btn.label == "Hang up" {
                log("  hang up title did not flip, AXPress fallback")
                let ok = press(btn.el)
                log("  AXPress \"Hang up\"" + (ok ? "" : " failed"))
            }
        }
        if !turningOn && findVoiceButton()?.label == "Start voice chat" {
            finishVoice(turningOn: false, on: false, confirmed: true)
            return
        }
        if Date() < deadline {
            verifyVoice(turningOn: turningOn, allowRetry: allowRetry, deadline: deadline)
            return
        }
        if allowRetry {
            if turningOn {
                if voiceAppearsOn() {
                    log("  retry skipped: voice is already on")
                    finishVoice(turningOn: true, on: true, confirmed: true)
                    return
                }
                if let again = findVoiceButton(), again.label == "Start voice chat", findMuteToggle() == nil {
                    log("  retry: first press failed and voice is still off, pressing \"Start voice chat\" again")
                    let ok = press(again.el)
                    verifyVoice(turningOn: true, allowRetry: false, deadline: Date().addingTimeInterval(ok ? 4.0 : 1.5))
                    return
                }
                log("  retry skipped: not pressing Start voice chat again")
            } else if let again = findVoiceButton(), again.label == "Hang up" {
                log("  retry: voice did not end, pressing \"Hang up\" again")
                _ = press(again.el)
                verifyVoice(turningOn: false, allowRetry: false, deadline: Date().addingTimeInterval(2.0))
                return
            }
        } else if turningOn {
            log("  voice still starting or the button has not flipped; not pressing Start voice chat again")
        }
        if turningOn {
            let on = voiceAppearsOn()
            finishVoice(turningOn: true, on: on, confirmed: on)
        } else {
            let off = findVoiceButton()?.label == "Start voice chat"
            finishVoice(turningOn: false, on: !off, confirmed: off)
        }
    }
}

var lastGrokTap = Date.distantPast

func onGrokKey() {
    if HotkeyCapture.shared.isRecording { return }
    guard Settings.shared.f4Enabled else { return }
    if f4InProgress { log("F4 ignored (previous F4 still in progress)"); return }
    let now = Date()
    if now.timeIntervalSince(lastGrokTap) < REPEAT_WINDOW {
        log("repeat press ignored")
        return
    }
    lastGrokTap = now
    AudioChatIdle.shared.noteInteraction("F4")
    startGrokVoice()
}

// MARK: - F5 mic (tap = toggle mute, hold = push-to-talk), same logic as Hammerspoon onPress/onRelease

final class MicKey {
    static let shared = MicKey()
    var pressTime = Date()
    var wasMuted = false
    var active = false          // this press was accepted (call active, state read)
    var holdWork: DispatchWorkItem?
    var down = false
    var talking = false         // push-to-talk unmuted this hold
    var busyUntil = Date.distantPast
    var ignoreUntil = Date.distantPast   // swallow a second F5 event from the same physical key

    // Click the mic checkbox. AXPress does nothing on Grok's bottom voice bar, so it is only the fallback.
    func clickMic(wantMuted: Bool, why: String, pushToTalk: Bool = false) {
        let hidden = grokBotApp()?.isHidden == true
        if hidden { revealGrokUI(reason: "mic") }
        let fire = {
            guard let hit = findMuteToggle() else { log("  \(why): mute button gone"); return }
            if !grokIsFrontmost() {
                log("  \(why): Grok not frontmost, not raising")
                self.axMicFallback(wantMuted: wantMuted, why: why, pushToTalk: pushToTalk)
                return
            }
            _ = clickAXElementCenter(hit.el)
            self.watchMic(wantMuted: wantMuted, why: why, pushToTalk: pushToTalk, allowAX: true)
        }
        if hidden {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: fire)
        } else {
            fire()
        }
    }

    func watchMic(wantMuted: Bool, why: String, pushToTalk: Bool, allowAX: Bool) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            self.reportMic(wantMuted: wantMuted, why: why, pushToTalk: pushToTalk)
        }
        guard allowAX else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            let after = readGrokMic()
            if after.map({ ($0.0 == .muted) == wantMuted }) == true { return }
            self.axMicFallback(wantMuted: wantMuted, why: why, pushToTalk: pushToTalk)
        }
    }

    func axMicFallback(wantMuted: Bool, why: String, pushToTalk: Bool) {
        guard let hit = findMuteToggle() else { log("  \(why): mute button gone, no AXPress"); return }
        let expect = wantMuted ? "Unmute" : "Mute"
        if hit.label == expect { return }
        log("  \(why) title did not flip, AXPress fallback")
        _ = press(hit.el)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            self.reportMic(wantMuted: wantMuted, why: why + " AXPress", pushToTalk: pushToTalk)
        }
    }

    func reportMic(wantMuted: Bool, why: String, pushToTalk: Bool) {
        let after = readGrokMic()
        let ok = after.map { ($0.0 == .muted) == wantMuted } ?? false
        let name = wantMuted ? "mute" : "unmute"
        log("  " + (ok ? "\(name) confirmed" : "\(name) NOT confirmed") + " (\(why)): " + describeMic(after))
        if let (st, _) = after {
            LiveBadge.shared.apply(st == .muted ? .muted : .live)
            let sticky = pushToTalk && st == .live
            overlay.showMic(muted: st == .muted, sublabel: sticky ? "PUSH TO TALK" : nil, sticky: sticky,
                            seconds: st == .muted && pushToTalk ? PTT_RELEASE_SECONDS : MIC_OVERLAY_SECONDS)
        }
        LiveBadge.shared.refreshSoon()
    }

    func onPress() {
        if HotkeyCapture.shared.isRecording { return }
        guard Settings.shared.f5Enabled else { return }
        if down { return }   // key repeat, or the dictation key and F5 both arriving for one press
        if Date() < ignoreUntil { log("F5 ignored (duplicate key)"); return }
        if Date() < busyUntil { log("F5 pressed too soon after last change, ignored"); return }
        guard let (state, _) = readGrokMic() else {
            log("F5 pressed: " + describeMic(nil) + ", doing nothing")
            return
        }
        down = true
        active = true
        talking = false
        ignoreUntil = Date().addingTimeInterval(0.45)
        AudioChatIdle.shared.noteInteraction("F5")
        pressTime = Date()
        wasMuted = state == .muted
        log("F5 pressed (front app \(frontmostID())): Grok mic is " + describeMic(readGrokMic()))
        holdWork?.cancel()
        if wasMuted && Settings.shared.pttEnabled {
            // Don't unmute yet. A normal tap (under 0.6 s) unmutes once on release and stays live.
            // Only a longer hold becomes push-to-talk.
            let w = DispatchWorkItem { [weak self] in
                guard let self, self.down, self.wasMuted, !self.talking else { return }
                self.talking = true
                self.clickMic(wantMuted: false, why: "push-to-talk", pushToTalk: true)
            }
            holdWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + PTT_HOLD, execute: w)
        } else if !wasMuted {
            // Mic is live. Click Mute now. Release must not click again.
            clickMic(wantMuted: true, why: "mute")
        }
    }

    // Menu-bar click during a call: one toggle, from any app, without bringing Grok forward.
    func clickToggle() {
        if Date() < busyUntil { log("menu-bar click too soon after last change, ignored"); return }
        guard let (st, _) = readGrokMic() else { log("menu-bar click: " + describeMic(nil) + ", nothing pressed"); return }
        log("menu-bar click (front app \(frontmostID())): Grok mic is " + describeMic(readGrokMic()))
        AudioChatIdle.shared.noteInteraction("menu bar")
        busyUntil = Date().addingTimeInterval(0.4)
        clickMic(wantMuted: st != .muted, why: "menu bar")
    }

    func onRelease() {
        guard down else { return }
        down = false
        holdWork?.cancel(); holdWork = nil
        // A second F5 event (dictation key plus F5) arrives just after the first and would undo the toggle.
        ignoreUntil = Date().addingTimeInterval(0.35)
        guard active else { return }
        active = false
        AudioChatIdle.shared.noteInteraction("F5 release")
        guard Settings.shared.f5Enabled else { return }
        let held = Date().timeIntervalSince(pressTime)
        if talking {
            log(String(format: "F5 released (push-to-talk, held %.0f ms)", held * 1000))
            clickMic(wantMuted: true, why: "push-to-talk release", pushToTalk: true)
            return
        }
        if wasMuted {
            log(String(format: "F5 tap: unmute (held %.0f ms)", held * 1000))
            clickMic(wantMuted: false, why: "unmute")
            return
        }
        // Mute was already clicked on key down. Do not click again on release.
        log(String(format: "F5 released (held %.0f ms), mute already clicked", held * 1000))
    }
}

// MARK: - Raw key capture (no Karabiner needed)

// Catches the physical F4 (Spotlight/search) and F5 (dictation/mic) keys with a HID-level event tap,
// runs the same F4/F5 actions, and swallows the events so Spotlight and Dictation don't also open.
// Codes: Spotlight key = keyCode 177, Dictation key = keyCode 176 (sent when the F-keys act as media keys);
// plain F4 = 118, F5 = 96 (sent when "Use F1, F2, etc. keys as standard function keys" is on, captured only
// without Fn/Cmd/Ctrl/Opt/Shift so Fn+F4 and Fn+F5 stay normal). Those codes stay the defaults; Settings can assign others.
// System-defined media-key events are logged so any other code the keyboard sends shows up in the log.

var keyTapPort: CFMachPort?
var keyTapSeen = Set<String>()
var f5Swallowing = false
var f5EventTapAt = Date.distantPast
var f5CarbonAt = Date.distantPast

// Volume, brightness, and playback stay available during a call. Other system media keys
// (the dictation/mic key that rides along with keyCode 176) are swallowed with F5.
let MEDIA_KEYS_PASSED: Set<Int> = [0, 1, 2, 3, 7, 16, 17, 18, 19, 20, 21, 22]

func logRawKeyOnce(_ msg: String) {
    if keyTapSeen.insert(msg).inserted { log("raw key seen: " + msg) }
}

enum RawKey { case call, mute }

func classifyKey(_ type: CGEventType, _ e: CGEvent) -> RawKey? {
    guard type == .keyDown || type == .keyUp else { return nil }
    let code = e.getIntegerValueField(.keyboardEventKeycode)
    let f = e.flags
    // Call wins only when the assignments differ; Settings refuses a shared key.
    if Settings.shared.callKey.matches(code: code, flags: f) { return .call }
    if Settings.shared.muteKey.matches(code: code, flags: f) { return .mute }
    return nil
}

func muteKeyUsesDictation() -> Bool {
    Settings.shared.muteKey.matchCodes.contains(KEY_DICTATION)
}

let keyTapCallback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let p = keyTapPort { CGEvent.tapEnable(tap: p, enable: true) }
        log("key tap re-enabled after \(type == .tapDisabledByTimeout ? "timeout" : "user input")")
        return Unmanaged.passUnretained(event)
    }
    if type.rawValue == 14 {   // NSSystemDefined (media keys)
        if let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 {
            let data1 = ns.data1
            let keyType = Int((data1 & 0xFFFF0000) >> 16)
            let down = ((data1 & 0xFF00) >> 8) == 0x0A
            // Swallow the dictation key's system event even with no call, so it cannot open Siri.
            // Only while the Mute key is still the default F5 / Dictation key.
            // Volume, brightness, and playback stay in MEDIA_KEYS_PASSED.
            if HotkeyCapture.shared.isRecording {
                return nil
            }
            if Settings.shared.f5Enabled && muteKeyUsesDictation() && (f5Swallowing || !MEDIA_KEYS_PASSED.contains(keyType)) {
                if down { f5Swallowing = true }
                log("F5 system key swallowed keyType=\(keyType) " + (down ? "down" : "up"))
                return nil
            }
            logRawKeyOnce("system-defined keyType=\(keyType)" + (down ? " down" : " up"))
        }
        return Unmanaged.passUnretained(event)
    }
    let code = event.getIntegerValueField(.keyboardEventKeycode)
    if code >= 128 || code == KEY_F4 || code == KEY_F5 {
        logRawKeyOnce("keyCode=\(code) \(type == .keyDown ? "down" : "up") flags=0x\(String(event.flags.rawValue, radix: 16))")
    }
    // Recording a new Call or Mute key takes the next key press and does not start or mute a call.
    if HotkeyCapture.shared.isRecording && (type == .keyDown || type == .keyUp) {
        if type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            let flags = event.flags
            DispatchQueue.main.async { HotkeyCapture.shared.consider(code: code, flags: flags) }
        }
        return nil
    }
    guard let k = classifyKey(type, event) else { return Unmanaged.passUnretained(event) }
    let isDown = type == .keyDown
    let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
    // The dictation key (176) always stays in this app while it is the Mute key. Passing it through opens Siri.
    if k == .mute && code == KEY_DICTATION {
        guard Settings.shared.f5Enabled else { return Unmanaged.passUnretained(event) }
        if isDown {
            if !isRepeat {
                f5Swallowing = true
                f5EventTapAt = Date()
                if LiveBadge.shared.state == .none {
                    log("mute key ignored (no call)")
                } else if Date().timeIntervalSince(f5CarbonAt) < 0.4 {
                    log("mute key down swallowed (Cmd+Shift+0 already handled it)")
                } else {
                    DispatchQueue.main.async { log("mute key down (raw keyCode \(code))"); MicKey.shared.onPress() }
                }
            }
        } else {
            log("mute key up swallowed (raw keyCode \(code))")
            if LiveBadge.shared.state != .none && Date().timeIntervalSince(f5CarbonAt) >= 0.4 {
                DispatchQueue.main.async { MicKey.shared.onRelease() }
            }
        }
        return nil
    }
    // Assigned keys act while Grok Bot or Hey Grok is in front. In any other app they act only when
    // "Allow in other apps" is on; otherwise they go to that app untouched.
    if !Settings.shared.useF4F5PrimaryHotkeys && !grokOrHeyGrokIsFrontmost() {
        f5Swallowing = false
        return Unmanaged.passUnretained(event)
    }
    switch k {
    case .call:
        guard Settings.shared.f4Enabled else { return Unmanaged.passUnretained(event) }
        if isDown && !isRepeat {
            let name = Settings.shared.callKey.displayName
            DispatchQueue.main.async { log("call key \(name) (raw keyCode \(code))"); onGrokKey() }
        }
    case .mute:
        guard Settings.shared.f5Enabled else { return Unmanaged.passUnretained(event) }
        if isDown {
            if !isRepeat {
                // No active Grok call: let the mute key through, except the Dictation key handled above.
                f5Swallowing = LiveBadge.shared.state != .none
                if !f5Swallowing {
                    log("mute key down (raw keyCode \(code)): no Grok call, passed through")
                    return Unmanaged.passUnretained(event)
                }
                f5EventTapAt = Date()
                // Cmd+Shift+0 is the Carbon fallback. If that hotkey already ran for this
                // physical press, swallow the key but do not toggle a second time.
                if Date().timeIntervalSince(f5CarbonAt) < 0.4 {
                    log("mute key down swallowed (Cmd+Shift+0 already handled it)")
                } else {
                    let name = Settings.shared.muteKey.displayName
                    DispatchQueue.main.async { log("mute key \(name) down (raw keyCode \(code))"); MicKey.shared.onPress() }
                }
            } else if !f5Swallowing { return Unmanaged.passUnretained(event) }
        } else {
            if !f5Swallowing { return Unmanaged.passUnretained(event) }
            log("mute key up swallowed (raw keyCode \(code))")
            if Date().timeIntervalSince(f5CarbonAt) >= 0.4 {
                DispatchQueue.main.async { MicKey.shared.onRelease() }
            }
        }
    }
    return nil   // swallow key down and key up: Grok must not see them
}

enum KeyTap {
    static var on: Bool { keyTapPort.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    static func start() {
        guard keyTapPort == nil else { return }
        let listen = CGPreflightListenEventAccess()
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << 14)
        guard let port = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: keyTapCallback, userInfo: nil) else {
            log("event tap NOT on (tapCreate failed; inputMonitoring=\(listen ? "granted" : "NOT granted"), accessibility=\(AXIsProcessTrusted() ? "granted" : "NOT granted"))")
            if !listen { _ = CGRequestListenEventAccess() }
            // Try again in a few seconds in case a permission was just granted.
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { start() }
            return
        }
        keyTapPort = port
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        log("event tap on (call key \(Settings.shared.callKey.displayName), mute key \(Settings.shared.muteKey.displayName); inputMonitoring=\(listen ? "granted" : "not needed/NOT granted"))")
    }
}

// MARK: - Hotkeys

final class Hotkeys {
    static let shared = Hotkeys()
    var f18: EventHotKeyRef?
    var f5combo: EventHotKeyRef?
    var handlerInstalled = false

    func installHandler() {
        guard !handlerInstalled else { return }
        var specs = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        let handler: EventHandlerUPP = { _, event, _ in
            guard let event else { return noErr }
            var hkID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hkID)
            let released = GetEventKind(event) == UInt32(kEventHotKeyReleased)
            let id = hkID.id
            DispatchQueue.main.async {
                switch id {
                case 1: if !released { onGrokKey() }
                case 2:
                    // The event tap already toggles a raw F5. Ignore the Carbon hotkey if it
                    // is the same physical press, so mute is not flipped twice.
                    if Date().timeIntervalSince(f5EventTapAt) < 0.4 {
                        log("Cmd+Shift+0 ignored (F5 event tap already handled this press)")
                        break
                    }
                    if LiveBadge.shared.state == .none {
                        if !released { log("F5 ignored (no call)") }
                        break
                    }
                    if !released { f5CarbonAt = Date() }
                    if released { MicKey.shared.onRelease() } else { MicKey.shared.onPress() }
                default: break
                }
            }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), handler, 2, &specs, nil, nil)
        handlerInstalled = true
    }

    // Register or unregister to match the settings, live.
    func apply() {
        guard handlerInstalled else { return }
        let sig = OSType(0x47525643) // 'GRVC'
        if Settings.shared.f4Enabled && f18 == nil {
            let st = RegisterEventHotKey(UInt32(kVK_F18), 0, EventHotKeyID(signature: sig, id: 1), GetApplicationEventTarget(), 0, &f18)
            log(st == noErr ? "F4 (F18) hotkey on" : "could not register F18 hotkey: \(st)")
        } else if !Settings.shared.f4Enabled, let r = f18 {
            UnregisterEventHotKey(r); f18 = nil; log("F4 (F18) hotkey off")
        }
        if Settings.shared.f5Enabled && f5combo == nil {
            let mods = UInt32(cmdKey | shiftKey)
            let st = RegisterEventHotKey(UInt32(kVK_ANSI_0), mods, EventHotKeyID(signature: sig, id: 2), GetApplicationEventTarget(), 0, &f5combo)
            log(st == noErr ? "F5 (Cmd+Shift+0) hotkey on" : "could not register Cmd+Shift+0 hotkey: \(st)")
        } else if !Settings.shared.f5Enabled, let r = f5combo {
            UnregisterEventHotKey(r); f5combo = nil; log("F5 (Cmd+Shift+0) hotkey off")
        }
    }
}

// MARK: - Look and feel

enum UI {
    static let bg = Color(red: 0.09, green: 0.09, blue: 0.10)
    static let card = Color.white.opacity(0.055)
    static let cardStroke = Color.white.opacity(0.08)
    static let secondary = Color.white.opacity(0.58)
    static let tertiary = Color.white.opacity(0.40)
    static let accent = Color(red: 0.36, green: 0.55, blue: 0.98)
    static let green = Color(red: 0.13, green: 0.77, blue: 0.37)
    static let red = Color(red: 0.90, green: 0.20, blue: 0.20)
    static let pad: CGFloat = 20
}

func bundledImage(_ name: String) -> NSImage? {
    guard let url = Bundle.main.url(forResource: name, withExtension: "png") else { return nil }
    return NSImage(contentsOf: url)
}

struct BundledImage: View {
    let name: String
    var body: some View {
        if let img = bundledImage(name) {
            Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
        } else {
            Color.clear
        }
    }
}

struct IconBadge: View {
    let symbol: String
    var tint: Color = UI.accent
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(tint.opacity(0.18))
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
        }
        .frame(width: 28, height: 28)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(UI.card))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UI.cardStroke, lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
    }
}


// macOS-style switch drawn in SwiftUI, so it looks the same on screen and in snapshots.
struct MacSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        ZStack(alignment: on ? .trailing : .leading) {
            Capsule().fill(on ? UI.accent : Color.white.opacity(0.18))
                .overlay(Capsule().stroke(Color.white.opacity(on ? 0.0 : 0.08), lineWidth: 1))
            Circle().fill(Color.white)
                .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
                .padding(2)
        }
        .frame(width: 38, height: 22)
        .contentShape(Capsule())
        .onTapGesture { withAnimation(.easeInOut(duration: 0.15)) { configuration.isOn.toggle() } }
        .accessibilityAddTraits(.isButton)
    }
}

struct SettingRow: View {
    let symbol: String
    var tint: Color = UI.accent
    let title: String
    let detail: String
    var status: String? = nil
    var statusColor: Color = UI.secondary
    var indented = false
    var disabled = false
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if indented { Spacer().frame(width: 28) }
            IconBadge(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    if let s = status {
                        Text(s).font(.system(size: 11, weight: .medium)).foregroundStyle(statusColor)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(statusColor.opacity(0.15)))
                    }
                }
                Text(detail).font(.system(size: 11.5)).foregroundStyle(UI.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            Toggle("", isOn: $isOn).toggleStyle(MacSwitchStyle()).labelsHidden()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .opacity(disabled ? 0.45 : 1)
        .disabled(disabled)
    }
}

struct RowDivider: View {
    var inset: CGFloat = 56
    var body: some View { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).padding(.leading, inset) }
}

struct CustomSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let frac = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
            let knob: CGFloat = 16
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.15)).frame(height: 4)
                Capsule().fill(UI.accent).frame(width: max(0, frac * (w - knob)) + knob / 2, height: 4)
                Circle().fill(Color.white).frame(width: knob, height: knob)
                    .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
                    .offset(x: frac * (w - knob))
            }
            .frame(height: g.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let f = min(1, max(0, (v.location.x - knob / 2) / max(1, w - knob)))
                let raw = range.lowerBound + Double(f) * (range.upperBound - range.lowerBound)
                value = min(range.upperBound, max(range.lowerBound, (raw / step).rounded() * step))
            })
        }
    }
}

struct SliderRow: View {
    let symbol: String
    let title: String
    let detail: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let text: String

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            IconBadge(symbol: symbol, tint: UI.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text(detail).font(.system(size: 11.5)).foregroundStyle(UI.secondary)
            }
            Spacer(minLength: 12)
            CustomSlider(value: $value, range: range, step: step).frame(width: 130, height: 20)
            Text(text).font(.system(size: 11.5, weight: .medium)).foregroundStyle(UI.secondary)
                .frame(width: 42, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// 0 is Never. The default is 15, registered in Settings and restored by Reset to defaults.
let AUTO_CLOSE_MINUTES: [Int] = [1, 5, 10, 15, 30, 45, 60, 0]

func autoCloseChoiceTitle(_ minutes: Int) -> String {
    if minutes == 0 { return "Never" }
    if minutes == 1 { return "1 minute" }
    return "\(minutes) minutes"
}

func autoCloseDurationPhrase(_ minutes: Int) -> String {
    if minutes == 0 { return "never" }
    if minutes == 1 { return "1 minute" }
    return "\(minutes) minutes"
}

struct AutoCloseChoices: View {
    @ObservedObject var s = Settings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Close after").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
            Text("1 minute, 5, 10, 15, 30, 45 or 60 minutes, or Never. Reset to defaults restores 15 minutes.")
                .font(.system(size: 11.5)).foregroundStyle(UI.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                choiceRow(Array(AUTO_CLOSE_MINUTES.prefix(3)))
                choiceRow(Array(AUTO_CLOSE_MINUTES.dropFirst(3).prefix(3)))
                choiceRow(Array(AUTO_CLOSE_MINUTES.suffix(2)))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .opacity(s.autoCloseEnabled ? 1 : 0.45)
        .disabled(!s.autoCloseEnabled)
    }

    private func choiceRow(_ minutes: [Int]) -> some View {
        HStack(spacing: 6) {
            ForEach(minutes, id: \.self) { minutes in choice(minutes) }
            Spacer(minLength: 0)
        }
    }

    private func choice(_ minutes: Int) -> some View {
        let on = s.autoCloseMinutes == minutes
        return Button(autoCloseChoiceTitle(minutes)) { s.autoCloseMinutes = minutes }
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: on ? .semibold : .medium))
            .foregroundStyle(Color.white.opacity(on ? 1 : 0.78))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(on ? UI.accent : Color.white.opacity(0.08)))
            .overlay(Capsule().stroke(Color.white.opacity(on ? 0 : 0.10), lineWidth: 1))
    }
}

struct WakeSensitivityChoices: View {
    @ObservedObject var s = Settings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Wake word sensitivity").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
            Text("Normal is the default. It boosts quiet speech so a normal voice can work from across a room, and it still ignores phrases like \"a rock\". High also accepts \"grok\" after any short word. Low is for close, clear speech.")
                .font(.system(size: 11.5)).foregroundStyle(UI.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                ForEach(WakeSensitivity.allCases, id: \.self) { level in
                    let on = s.wakeSensitivity == level
                    Button(level.title) { s.wakeSensitivity = level }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: on ? .semibold : .medium))
                        .foregroundStyle(Color.white.opacity(on ? 1 : 0.78))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(on ? UI.accent : Color.white.opacity(0.08)))
                        .overlay(Capsule().stroke(Color.white.opacity(on ? 0 : 0.10), lineWidth: 1))
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(0.6)
            .foregroundStyle(UI.tertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4)
    }
}


// MARK: - Wake word ("hey Grok" starts a call, or unmutes)

let WAKE_PHRASE = "hey Grok"

func normalizePhrase(_ t: String) -> String {
    let lowered = t.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
    let cleaned = String(lowered.map { ($0.isLetter || $0.isNumber || $0 == " ") ? $0 : " " })
    return cleaned.split(separator: " ").joined(separator: " ")
}

// Strong "hey" mishearings. These may sit in front of either a clear "grok" or a looser rhyme such as "rock".
let HEY_STRONG: Set<String> = ["hey", "hay", "hej", "heh"]
// Weak leads. They count only beside a clear "grok", so "a rock", "hi rock" and "ok rock" do not fire.
let HEY_WEAK: Set<String> = ["hi", "a", "eh", "he", "hate", "ok", "okay"]

// Clear Grok mishearings, not ordinary English words.
let GROK_STRONG: Set<String> = ["grok", "groks", "grock", "grocks", "grokk", "groc", "groke", "grohk",
                                "growk", "groq", "gronk", "grop", "grak", "grogg"]
// Ambiguous words. Only a strong "hey"/"hay" in front of these counts.
let GROK_WEAK: Set<String> = ["grog", "brock", "brok", "broc", "rock", "rok", "roc", "crock", "croc",
                              "crok", "grow", "drock", "frock", "glock"]

// Longest prefix first, so "okay" wins over "ok" and "hey" wins over "he".
let GLUED_HEY: [(String, Bool)] = [
    ("hey", true), ("hay", true), ("hej", true), ("heh", true),
    ("hate", false), ("okay", false), ("ok", false), ("hi", false),
    ("eh", false), ("he", false), ("a", false), ("e", false),
]

func wakePair(hey: String, grok: String) -> Bool {
    if HEY_STRONG.contains(hey) && (GROK_STRONG.contains(grok) || GROK_WEAK.contains(grok)) { return true }
    if HEY_WEAK.contains(hey) && GROK_STRONG.contains(grok) { return true }
    return false
}

// "hey grok", "hey brock", "hey rock", "a grok", "hi grok", "heygrok", "Hey, Grok."
// Not "a rock", "hi rock", "ok rock", or other everyday phrases built from those loose pairs.
func matchesWake(_ heard: String) -> Bool {
    let w = normalizePhrase(heard).split(separator: " ").map(String.init)
    for (i, word) in w.enumerated() {
        for (prefix, strong) in GLUED_HEY where word.hasPrefix(prefix) && word.count > prefix.count {
            let rest = String(word.dropFirst(prefix.count))
            if strong && (GROK_STRONG.contains(rest) || GROK_WEAK.contains(rest)) { return true }
            if !strong && GROK_STRONG.contains(rest) { return true }
            break
        }
        if i + 1 < w.count && wakePair(hey: word, grok: w[i + 1]) { return true }
    }
    return false
}

struct WakeTok { var word: String; var at: Date }

// How many leading words of `incoming` are already the tail of `recent` (a growing partial).
// Nil when this partial is a new fragment, such as "Hey" followed later by "Grok".
func hypothesisOverlap(_ recent: [String], _ incoming: [String]) -> Int? {
    let maxLen = min(recent.count, incoming.count)
    guard maxLen > 0 else { return nil }
    for len in stride(from: maxLen, through: 1, by: -1) {
        if Array(recent.suffix(len)) == Array(incoming.prefix(len)) { return len }
    }
    return nil
}

func gluedMatches(_ word: String, _ sensitivity: WakeSensitivity) -> Bool {
    for (prefix, strong) in GLUED_HEY where word.hasPrefix(prefix) && word.count > prefix.count {
        let rest = String(word.dropFirst(prefix.count))
        if sensitivity == .low { return strong && GROK_STRONG.contains(rest) }
        if strong && (GROK_STRONG.contains(rest) || GROK_WEAK.contains(rest)) { return true }
        if !strong && GROK_STRONG.contains(rest) { return true }
        return false
    }
    return false
}

func pairMatches(_ hey: String, _ grok: String, _ sensitivity: WakeSensitivity) -> Bool {
    if sensitivity == .low { return HEY_STRONG.contains(hey) && GROK_STRONG.contains(grok) }
    return wakePair(hey: hey, grok: grok)
}

// Match "hey" then "grok" across the recent word list, including words that arrived in different partials.
// Normal also accepts a lone strong "grok" when nothing else was heard in the window, which is what a
// far microphone often returns. It does not accept "a rock" or "grok" inside a sentence.
func wakeMatch(_ words: [WakeTok], sensitivity: WakeSensitivity, now: Date) -> String? {
    let window = sensitivity.matchWindow
    let maxBetween: Int
    switch sensitivity {
    case .low: maxBetween = 0
    case .normal: maxBetween = 1
    case .high: maxBetween = 3
    }
    let live = words.filter { now.timeIntervalSince($0.at) <= window + 0.05 }
    for i in live.indices {
        let g = live[i]
        if gluedMatches(g.word, sensitivity) { return g.word }
        let start = max(0, i - (maxBetween + 1))
        if start < i {
            for j in stride(from: i - 1, through: start, by: -1) {
                let h = live[j]
                if g.at.timeIntervalSince(h.at) > window { break }
                if pairMatches(h.word, g.word, sensitivity) { return "\(h.word) \(g.word)" }
                if sensitivity == .high && (GROK_STRONG.contains(g.word) || GROK_WEAK.contains(g.word))
                    && h.word.count <= 10 && i - j <= 2 {
                    return "\(h.word) \(g.word)"
                }
            }
        }
        if sensitivity != .low && GROK_STRONG.contains(g.word) {
            let before = live.contains { $0.at < g.at && g.at.timeIntervalSince($0.at) <= window }
            if !before { return g.word }
        }
    }
    return nil
}

func wakeWordSelfCheck() {
    let yes = ["hey Grok", "Hey, Grok!", "hey brock", "hey rock", "a grok", "hi grok", "heygrok", "hay grok",
               "hey grock", "ok grok", "hey, grok."]
    let no = ["a rock", "hi rock", "ok rock", "okay rock", "play a rock song", "the weather is nice today",
              "i want a grog", "grow up", "ok grow", "hi rock and roll", "a brock"]
    for s in yes where !matchesWake(s) { log("wake word self-check FAIL expected match: \"\(s)\"") }
    for s in no where matchesWake(s) { log("wake word self-check FAIL expected miss: \"\(s)\"") }
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    func tok(_ w: String, _ dt: TimeInterval) -> WakeTok { WakeTok(word: w, at: t0.addingTimeInterval(dt)) }
    let now = t0.addingTimeInterval(1.0)
    let split = wakeMatch([tok("hey", 0.2), tok("grok", 0.7)], sensitivity: .normal, now: now)
    if split == nil { log("wake word self-check FAIL split partials did not match") }
    let late = wakeMatch([tok("hey", 0.0), tok("grok", 0.9)], sensitivity: .normal, now: t0.addingTimeInterval(5))
    if late != nil { log("wake word self-check FAIL stale hey+grok matched") }
    let sentence = wakeMatch([tok("the", 0.2), tok("weather", 0.4), tok("is", 0.6), tok("grok", 0.8)], sensitivity: .normal, now: now)
    if sentence != nil { log("wake word self-check FAIL grok inside a sentence matched") }
    let alone = wakeMatch([tok("grok", 0.5)], sensitivity: .normal, now: now)
    if alone == nil { log("wake word self-check FAIL lone grok did not match at normal") }
    let rock = wakeMatch([tok("a", 0.4), tok("rock", 0.6)], sensitivity: .normal, now: now)
    if rock != nil { log("wake word self-check FAIL a rock matched at normal") }
    let lowRock = wakeMatch([tok("hey", 0.4), tok("rock", 0.6)], sensitivity: .low, now: now)
    if lowRock != nil { log("wake word self-check FAIL hey rock matched at low") }
}

final class WakeWord {
    static let shared = WakeWord()
    let engine = AVAudioEngine()
    let recognizer: SFSpeechRecognizer? = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    var request: SFSpeechAudioBufferRecognitionRequest?
    var task: SFSpeechRecognitionTask?
    var listening = false          // engine + tap running
    var askedPermissions = false
    var lastFire = Date.distantPast
    var taskGen = 0
    var taskStart = Date()
    var lastPartial = ""
    var rotateTimer: Timer?
    let lock = NSLock()
    var peak: Float = 0
    var buffers = 0
    var levelTimer: Timer?
    var configObserver: NSObjectProtocol?
    var heardWords: [WakeTok] = []
    var sensitivity: WakeSensitivity = .normal
    var maxGain: Float = 10

    func applySensitivity(_ s: WakeSensitivity) {
        sensitivity = s
        lock.lock()
        maxGain = s.maxGain
        lock.unlock()
    }

    // Keep words from earlier partials. "Hey" then "Grok" a moment later matches immediately,
    // instead of waiting until the recognizer glues them into one phrase.
    func noteHeard(_ heard: String) -> String? {
        let incoming = normalizePhrase(heard).split(separator: " ").map(String.init)
        guard !incoming.isEmpty else { return nil }
        let now = Date()
        let recent = Array(heardWords.suffix(16).map(\.word))
        if let keep = hypothesisOverlap(recent, incoming) {
            for w in incoming.dropFirst(keep) { heardWords.append(WakeTok(word: w, at: now)) }
        } else {
            for w in incoming {
                if let last = heardWords.last, last.word == w, now.timeIntervalSince(last.at) < 0.25 { continue }
                heardWords.append(WakeTok(word: w, at: now))
            }
        }
        let cutoff = now.addingTimeInterval(-3)
        heardWords.removeAll { $0.at < cutoff }
        return wakeMatch(heardWords, sensitivity: sensitivity, now: now)
    }

    // Listen while enabled and the mic is not live: no call (start one) or a muted call (unmute).
    // An unmuted call pauses recognition so it doesn't sit on the open microphone.
    func update() {
        DispatchQueue.main.async {
            let st = LiveBadge.shared.state
            let holdingMic = wakeMicHeldForVoiceStart()
            let want = Settings.shared.wakeWordEnabled && st != .live && !holdingMic && SNAPSHOT == nil
            if want && !self.listening {
                IdleInputLevel.shared.stop()
                self.startIfAllowed()
            } else if !want && self.listening {
                let reason = !Settings.shared.wakeWordEnabled ? "switched off" : (holdingMic ? "holding mic for voice start" : "mic live")
                self.stop(reason: reason)
            }
            AudioChatIdle.shared.sync()
            IdleInputLevel.shared.update()
        }
    }

    func startIfAllowed() {
        let mic = AVCaptureDevice.authorizationStatus(for: .audio)
        let sp = SFSpeechRecognizer.authorizationStatus()
        if mic == .authorized && sp == .authorized { start(); return }
        if mic == .denied || mic == .restricted || sp == .denied || sp == .restricted {
            log("wake word: permission missing (microphone=\(mic.rawValue), speech=\(sp.rawValue))")
            return
        }
        guard !askedPermissions else { return }
        askedPermissions = true
        log("wake word: asking for Microphone and Speech Recognition permission")
        SFSpeechRecognizer.requestAuthorization { _ in
            AVCaptureDevice.requestAccess(for: .audio) { _ in
                DispatchQueue.main.async { self.askedPermissions = false; self.update() }
            }
        }
    }

    // Engine and tap stay up for the whole muted stretch; recognition tasks are recycled underneath.
    func start() {
        guard let rec = recognizer else { log("wake word: no en-US recognizer"); return }
        guard rec.supportsOnDeviceRecognition else { log("wake word: on-device recognition not supported, not listening"); return }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let dev = AVCaptureDevice.default(for: .audio)?.localizedName ?? "unknown"
        guard format.sampleRate > 0, format.channelCount > 0 else { log("wake word: no microphone input (device \(dev))"); return }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buf, _ in
            guard let self else { return }
            var p: Float = 0
            if let ch = buf.floatChannelData {
                let n = Int(buf.frameLength)
                for i in stride(from: 0, to: n, by: 4) { p = max(p, abs(ch[0][i])) }
            }
            self.lock.lock()
            self.peak = max(self.peak, p); self.buffers += 1
            let r = self.request
            let gain = self.maxGain
            self.lock.unlock()
            r?.append(boostedForRecognition(buf, maxGain: gain))
            AudioChatIdle.shared.noteAudioPeak(p)
        }
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            log("wake word: audio engine failed on \(dev): \(error.localizedDescription)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.update() }
            return
        }
        listening = true
        heardWords = []
        let mode = LiveBadge.shared.state == .muted ? "muted call" : "no call"
        log("wake word: listening for \"hey Grok\" (\(mode)) on \(dev) (\(Int(format.sampleRate)) Hz, \(format.channelCount) ch, on-device, sensitivity \(sensitivity.title))")
        if configObserver == nil {
            configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                guard let self, self.listening else { return }
                log("wake word: audio device changed, restarting listener")
                self.stop(reason: "device change")
                self.update()
            }
        }
        levelTimer?.invalidate()
        levelTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.lock.lock(); let p = self.peak, n = self.buffers; self.peak = 0; self.buffers = 0; self.lock.unlock()
            log("wake word: audio last 10 s: \(n) buffers, peak level \(String(format: "%.3f", p))" + (n == 0 ? " (NO INPUT)" : ""))
        }
        newTask(reason: "start")
    }

    func newTask(reason: String) {
        guard listening, let rec = recognizer else { return }
        task?.cancel()
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = true
        req.taskHint = .search
        req.contextualStrings = ["hey Grok", "Grok"]
        lock.lock(); let old = request; request = req; lock.unlock()
        old?.endAudio()
        taskGen += 1
        let gen = taskGen
        taskStart = Date()
        lastPartial = ""
        task = rec.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.listening, gen == self.taskGen else { return }
                if let result {
                    let heard = result.bestTranscription.formattedString
                    if heard != self.lastPartial && !heard.isEmpty {
                        self.lastPartial = heard
                        log("wake word heard: \"\(heard)\"")
                    }
                    if let hit = self.noteHeard(heard) { self.fire(hit); return }
                    if self.sensitivity != .low {
                        let alts = result.transcriptions.prefix(3).map { $0.formattedString }
                        if let alt = alts.first(where: matchesWake) { self.fire(alt); return }
                    }
                    if result.isFinal { self.newTask(reason: "final"); return }
                }
                if let error {
                    let ns = error as NSError
                    // 1110 = no speech; 216/301 = cancelled. Anything else is logged in full.
                    if ns.code != 1110 && ns.code != 216 && ns.code != 301 {
                        log("wake word: recognition error \(ns.domain) \(ns.code): \(ns.localizedDescription)")
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        if gen == self.taskGen { self.newTask(reason: "error \(ns.code)") }
                    }
                }
            }
        }
        // On-device tasks stop after about a minute; recycle every 45 s.
        rotateTimer?.invalidate()
        rotateTimer = Timer.scheduledTimer(withTimeInterval: 45, repeats: false) { [weak self] _ in
            guard let self, gen == self.taskGen else { return }
            self.newTask(reason: "rotate")
        }
    }

    func fire(_ heard: String) {
        guard Date().timeIntervalSince(lastFire) > 1.5 else { return }
        lastFire = Date()
        log("wake word: matched \"hey Grok\" in \"\(heard)\"")
        AudioChatIdle.shared.noteInteraction("wake word")
        stop(reason: "heard wake word")
        // No call: same path as F4, which brings Grok Bot forward and presses Start voice chat.
        guard findVoiceButton()?.label == "Hang up" else {
            log("wake word: no call active, starting voice")
            // Do not call update() here. The state poll would see "no call" and open the mic again
            // before Grok Bot has started its own, and the call never comes up.
            holdWakeMicForVoiceStart()
            startGrokVoice(reason: "wake word: starting voice", forcePress: true)
            return
        }
        // Call is up. Unmute only when Grok's mic is muted. Never toggle a live mic off.
        guard let hit = findMuteToggle(), hit.label == "Unmute" else {
            log("wake word: Grok mic is " + describeMic(readGrokMic()) + ", doing nothing")
            update()
            return
        }
        let r = AXUIElementPerformAction(hit.el, kAXPressAction as CFString)
        log("  wake word unmute: pressed \"Unmute\"" + (r == .success ? "" : " (AXPress failed \(r.rawValue))"))
        LiveBadge.shared.apply(.live)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            let after = readGrokMic()
            let live = after.map { $0.0 == .live } ?? false
            overlay.showMic(muted: !live)
            log("  wake word unmute: Grok mic now " + describeMic(after))
            LiveBadge.shared.refreshSoon()
        }
    }

    func stop(reason: String) {
        rotateTimer?.invalidate(); rotateTimer = nil
        levelTimer?.invalidate(); levelTimer = nil
        guard listening else { return }
        listening = false
        taskGen += 1
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        lock.lock(); let r = request; request = nil; lock.unlock()
        r?.endAudio()
        task?.cancel(); task = nil
        heardWords = []
        log("wake word: stopped listening (\(reason))")
    }
}

// Quiet speech is lifted toward a normal level. Audio that is already loud (arm's length) is left alone,
// so a close "hey Grok" is not clipped. Silence under the noise gate is not boosted into phantom words.
func boostedForRecognition(_ buf: AVAudioPCMBuffer, maxGain: Float) -> AVAudioPCMBuffer {
    guard maxGain > 1.01, let src = buf.floatChannelData else { return buf }
    let n = Int(buf.frameLength)
    let chans = Int(buf.format.channelCount)
    guard n > 0, chans > 0 else { return buf }
    var peak: Float = 0
    for c in 0..<chans {
        let samples = src[c]
        var i = 0
        while i < n {
            peak = max(peak, abs(samples[i]))
            i += 4
        }
    }
    if peak < 0.008 || peak >= 0.2 { return buf }
    let gain = min(maxGain, 0.24 / max(peak, 0.0001))
    guard gain > 1.05 else { return buf }
    guard let copy = AVAudioPCMBuffer(pcmFormat: buf.format, frameCapacity: buf.frameCapacity) else { return buf }
    copy.frameLength = buf.frameLength
    guard let dst = copy.floatChannelData else { return buf }
    for c in 0..<chans {
        let samples = src[c]
        let out = dst[c]
        for i in 0..<n {
            let y = samples[i] * gain
            out[i] = y > 1 ? 1 : (y < -1 ? -1 : y)
        }
    }
    return copy
}

// MARK: - Auto-close idle voice chats

// Ends a Grok voice chat after it sits idle. Talking (mic loudness), hotkeys, mute, push-to-talk
// and the wake word all count as activity. Never, or the switch off, does nothing.
final class AudioChatIdle {
    static let shared = AudioChatIdle()
    private let lock = NSLock()
    private var tracking = false
    private var lastAudioMark = Date.distantPast
    private var lastActivity = Date()
    private var timer: Timer?
    private var ending = false

    func noteInteraction(_ reason: String) {
        let run = {
            guard self.isTracking else { return }
            self.lastActivity = Date()
            log("auto-close: activity (\(reason))")
        }
        if Thread.isMainThread { run() } else { DispatchQueue.main.async(execute: run) }
    }

    // Speech-like peaks only. Called from the audio thread; a quiet room does not keep the chat open.
    func noteAudioPeak(_ peak: Float) {
        guard peak >= 0.04 else { return }
        let now = Date()
        lock.lock()
        let ready = tracking && now.timeIntervalSince(lastAudioMark) >= 5
        if ready { lastAudioMark = now }
        lock.unlock()
        guard ready else { return }
        DispatchQueue.main.async {
            guard self.isTracking else { return }
            self.lastActivity = Date()
        }
    }

    private var isTracking: Bool {
        lock.lock(); defer { lock.unlock() }
        return tracking
    }

    private func setTracking(_ on: Bool) {
        lock.lock()
        tracking = on
        if on { lastAudioMark = .distantPast }
        lock.unlock()
    }

    func refresh() {
        DispatchQueue.main.async { self.sync() }
    }

    func sync() {
        let call = LiveBadge.shared.state != .none && SNAPSHOT == nil
        let minutes = Settings.shared.autoCloseMinutes
        let enabled = Settings.shared.autoCloseEnabled && minutes > 0
        if call && enabled {
            if !isTracking {
                setTracking(true)
                ending = false
                lastActivity = Date()
                log("auto-close: watching idle time (\(autoCloseDurationPhrase(minutes)))")
            }
            if timer == nil {
                let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
                RunLoop.main.add(t, forMode: .common)
                timer = t
            }
        } else if isTracking || timer != nil {
            let was = isTracking
            setTracking(false)
            ending = false
            timer?.invalidate()
            timer = nil
            if was { log("auto-close: idle watch stopped") }
        }
    }

    private func tick() {
        guard isTracking, !ending else { return }
        let minutes = Settings.shared.autoCloseMinutes
        guard Settings.shared.autoCloseEnabled, minutes > 0 else { return }
        if Date().timeIntervalSince(lastActivity) >= TimeInterval(minutes * 60) {
            ending = true
            log("auto-close: idle for \(autoCloseDurationPhrase(minutes)), ending voice chat")
            endVoiceChatForIdle()
        }
    }

    private func endVoiceChatForIdle() {
        if f4InProgress {
            log("auto-close: voice action in progress, retrying")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                self.ending = false
                self.tick()
            }
            return
        }
        guard findVoiceButton()?.label == "Hang up" else {
            log("auto-close: no active call, not ending")
            ending = false
            return
        }
        startGrokVoice(reason: "auto-close: ending voice", forcePress: true)
    }
}

// Loudness tap used only while the wake-word recognizer is not running, so a conversation
// still counts as activity after recognition pauses for an unmuted mic.
final class IdleInputLevel {
    static let shared = IdleInputLevel()
    let engine = AVAudioEngine()
    var running = false
    var retryAfter = Date.distantPast

    func update() {
        let call = LiveBadge.shared.state != .none && SNAPSHOT == nil
        let enabled = Settings.shared.autoCloseEnabled && Settings.shared.autoCloseMinutes > 0
        let want = call && enabled && !WakeWord.shared.listening
        if want && !running { start() }
        else if !want && running { stop() }
    }

    func start() {
        guard Date() >= retryAfter else { return }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            retryAfter = Date().addingTimeInterval(5)
            return
        }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { buf, _ in
            var p: Float = 0
            if let ch = buf.floatChannelData {
                let n = Int(buf.frameLength)
                for i in stride(from: 0, to: n, by: 8) { p = max(p, abs(ch[0][i])) }
            }
            AudioChatIdle.shared.noteAudioPeak(p)
        }
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            retryAfter = Date().addingTimeInterval(5)
            log("auto-close: mic level monitor failed: \(error.localizedDescription)")
            return
        }
        running = true
        log("auto-close: watching mic level (speech recognition is paused)")
    }

    func stop() {
        guard running else { return }
        running = false
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
    }
}

// MARK: - Settings window

struct HotkeyAssignRow: View {
    let symbol: String
    let title: String
    let detail: String
    let slot: String
    let keyName: String
    @Binding var isOn: Bool
    @ObservedObject var s = Settings.shared

    var recording: Bool { s.recordingSlot == slot }

    var assigned: AssignedHotkey { slot == "call" ? s.callKey : s.muteKey }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                IconBadge(symbol: symbol, tint: UI.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(UI.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                Button(recording ? "Press a key" : keyName) {
                    if recording { HotkeyCapture.shared.cancel() }
                    else { HotkeyCapture.shared.begin(slot) }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(recording ? UI.accent : Color.white.opacity(0.10)))
                .overlay(Capsule().stroke(Color.white.opacity(recording ? 0 : 0.12), lineWidth: 1))
                Toggle("", isOn: $isOn).toggleStyle(MacSwitchStyle()).labelsHidden()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            if let warning = plainNavKeyWarning(slot: slot, key: assigned, enabled: isOn, allowInOtherApps: s.useF4F5PrimaryHotkeys) {
                Text(warning)
                    .font(.system(size: 11.5)).foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var s = Settings.shared
    var openTour: () -> Void = {}
    var previewWarning = false   // snapshots only: draw the warning over the Settings content
    var snapshotLayout = false   // snapshots only: no ScrollView (ImageRenderer draws ScrollView content blank)
    var useF4F5Primary: Bool { previewWarning || s.useF4F5PrimaryHotkeys }

    var body: some View {
        Group {
        if snapshotLayout { settingsStack } else { ScrollView(.vertical) { settingsStack } }
        }
        .frame(width: 520)
        .frame(height: snapshotLayout ? nil : min(820, ((NSScreen.main ?? NSScreen.screens[0]).visibleFrame.height) - 40))
        .background(UI.bg)
        .environment(\.colorScheme, .dark)
        .onAppear { s.refreshStatus() }
        .overlay {
            if previewWarning {
                ZStack {
                    Color.black.opacity(0.55)
                    F4F5WarningView(confirm: {}, cancel: {})
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(color: .black.opacity(0.5), radius: 18, y: 6)
                }
            }
        }
        .sheet(isPresented: $s.showF4F5Warning) {
            F4F5WarningView(confirm: { s.confirmF4F5Warning() }, cancel: { s.cancelF4F5Warning() })
        }
    }

    var settingsStack: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                BundledImage(name: "AppIconSource").frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Hey Grok").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                    Text("Keyboard shortcuts for Grok voice and your microphone.")
                        .font(.system(size: 12.5)).foregroundStyle(UI.secondary)
                }
                Spacer()
                if !s.accessibilityOK {
                    Label("Accessibility needed", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.orange)
                }
            }
            .padding(.bottom, 20)

            SectionLabel(text: "Flash overlays").padding(.bottom, 8)
            Card {
                SliderRow(symbol: "rectangle.expand.vertical", title: "Flash overlay size",
                          detail: "Size of the Call key and Mute key flash overlays, from 50% to 300%.",
                          value: $s.overlayScale, range: 0.5...3.0, step: 0.05,
                          text: "\(Int((s.overlayScale * 100).rounded()))%")

                RowDivider()
                HStack {
                    Spacer()
                    Button("Reset to defaults") { s.resetDisplayDefaults() }
                        .buttonStyle(.bordered)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }

            SectionLabel(text: "Shortcuts").padding(.top, 20).padding(.bottom, 8)
            Card {
                SettingRow(symbol: "keyboard", title: "Allow in other apps",
                           detail: useF4F5Primary
                               ? "On: the Call key (\(s.callKey.displayName)) and Mute key (\(s.muteKey.displayName)) work from any app, so they no longer do their normal job in other apps. They always work when Grok Bot or Hey Grok is in front."
                               : "Off: the Call key and Mute key always work when Grok Bot or Hey Grok is in front, and keep their normal job in other apps. Turn on to let them work from any app.",
                           isOn: Binding(get: { s.useF4F5PrimaryHotkeys }, set: { s.setF4F5Primary($0) }))
                RowDivider()
                HotkeyAssignRow(symbol: "waveform", title: "Call key",
                                detail: "Tap to start a voice chat, tap again to hang up. Default is F4. Click the key, then press a function key, an arrow key, Tab, or a key with modifiers.",
                                slot: "call", keyName: s.callKey.displayName, isOn: $s.f4Enabled)
                RowDivider()
                HotkeyAssignRow(symbol: "mic.fill", title: "Mute key",
                                detail: "Tap to mute or unmute. Hold for push-to-talk. Default is F5. Click the key, then press a function key, an arrow key, Tab, or a key with modifiers.",
                                slot: "mute", keyName: s.muteKey.displayName, isOn: $s.f5Enabled)
                RowDivider(inset: 84)
                SettingRow(symbol: "hand.tap.fill", title: "Push-to-talk",
                           detail: "Hold the Mute key about half a second while muted to talk; release to mute again. A shorter tap just unmutes.",
                           indented: true, disabled: !s.f5Enabled, isOn: $s.pttEnabled)
                if !s.hotkeyAssignNote.isEmpty {
                    RowDivider()
                    Text(s.hotkeyAssignNote)
                        .font(.system(size: 11.5)).foregroundStyle(Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                }
                RowDivider()
                HStack {
                    Spacer()
                    Button("Reset keys to defaults") { s.resetHotkeysToDefaults() }
                        .buttonStyle(.bordered)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }

            SectionLabel(text: "Voice").padding(.top, 20).padding(.bottom, 8)
            Card {
                SettingRow(symbol: "rectangle.on.rectangle", title: "On-screen overlays",
                           detail: "Show the big voice and microphone flashes at the bottom right.",
                           isOn: $s.overlaysEnabled)
                RowDivider()
                SettingRow(symbol: "play.circle", title: "Start voice when the Call key opens Grok",
                           detail: "When off, the Call key only opens or brings Grok Bot forward without starting voice.",
                           isOn: $s.startVoiceWhenF4Opens)
                RowDivider()
                SettingRow(symbol: "ear.badge.waveform", title: "Say 'hey Grok'",
                           detail: "Starts a voice chat when none is running, and unmutes a muted call. Pauses while the mic is live. On-device speech recognition.",
                           isOn: $s.wakeWordEnabled)
                RowDivider()
                SettingRow(symbol: "timer", title: "Auto-close audio chats",
                           detail: "End a Grok voice chat after it sits idle. Talking, mute, hotkeys and hey Grok count as activity. Never, or this switch off, leaves the chat open.",
                           isOn: $s.autoCloseEnabled)
                RowDivider()
                AutoCloseChoices()
                RowDivider()
                WakeSensitivityChoices()
                RowDivider()
                SettingRow(symbol: "minus.rectangle", title: "Minimize Grok after hanging up",
                           detail: "When on, Grok minimizes after the Call key ends a voice chat.",
                           isOn: $s.minimizeAfterHangUp)
            }

            SectionLabel(text: "General").padding(.top, 20).padding(.bottom, 8)
            Card {
                SettingRow(symbol: "power", title: "Open at login",
                           detail: s.loginItemNote.isEmpty ? "Start Hey Grok automatically when you log in." : s.loginItemNote,
                           isOn: Binding(get: { s.loginItemOn }, set: { s.setLoginItem($0) }))
            }

            HStack {
                Button(action: openTour) {
                    Label("Show tour again", systemImage: "sparkles")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                Spacer()
                Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")")
                    .font(.system(size: 11)).foregroundStyle(UI.tertiary)
            }
            .padding(.top, 20)
        }
        .padding(UI.pad + 4)
        .frame(width: 520)
        .background(UI.bg)
    }
}

// One-time warning shown before F4 & F5 become the primary Grok hotkeys.
let f4F5WarningItems: [(String, String, String)] = [
    ("globe", "Browsers (Chrome, Safari, Firefox)", "F5 refreshes the page"),
    ("chevron.left.forwardslash.chevron.right", "VS Code and Xcode", "F5 starts run/debug"),
    ("play.rectangle", "PowerPoint", "F5 starts the slideshow"),
    ("arrow.uturn.forward", "Word and Excel", "F4 repeats the last action"),
]

struct F4F5WarningView: View {
    var confirm: () -> Void
    var cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.orange.opacity(0.18))
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(.orange)
                }
                .frame(width: 36, height: 36)
                Text("Allow these keys in other apps?")
                    .font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("The Call key (\(Settings.shared.callKey.displayName)) and Mute key (\(Settings.shared.muteKey.displayName)) already work whenever Grok Bot or Hey Grok is in front. Turning this on takes over those keys in every other app too. While F4 and F5 are the defaults, these shortcuts in other apps will stop working:")
                .font(.system(size: 12.5)).foregroundStyle(UI.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(f4F5WarningItems.enumerated()), id: \.offset) { i, it in
                    if i > 0 { RowDivider(inset: 46) }
                    HStack(spacing: 12) {
                        Image(systemName: it.0).font(.system(size: 13, weight: .semibold)).foregroundStyle(UI.accent)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(it.1).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                            Text(it.2).font(.system(size: 12)).foregroundStyle(UI.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(UI.card))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(UI.cardStroke, lineWidth: 1))
            Text("You can turn this off anytime in Settings. F18 and Command+Shift+0 keep working either way.")
                .font(.system(size: 11.5)).foregroundStyle(UI.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Spacer()
                Button("Cancel", action: cancel).buttonStyle(.bordered).keyboardShortcut(.cancelAction)
                Button("Enable", action: confirm).buttonStyle(.borderedProminent).tint(UI.accent)
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.regular)
        }
        .padding(20)
        .frame(width: 440)
        .background(UI.bg)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Tour

struct TourPage {
    let image: String?
    let symbol: String?
    let title: String
    let body: String
    let points: [(String, String)]
}

let tourPages: [TourPage] = [
    TourPage(image: "LogoWithText", symbol: nil, title: "Welcome to Hey Grok",
             body: "Your keyboard shortcuts for Grok voice chat and your microphone, all in one small menu-bar app.",
             points: [("menubar.rectangle", "Look for the Grok face in the menu bar"),
                      ("hand.tap", "Click it for Settings and this tour")]),
    TourPage(image: "grok-logo-green", symbol: nil, title: "The Call key starts and ends voice",
             body: "The Call key defaults to F4 and can be changed in Settings. It brings Grok Bot forward and toggles voice.",
             points: [("1.circle", "Tap the Call key once, or say hey Grok, to start voice chat"),
                      ("2.circle", "Tap the Call key again to end it"),
                      ("hand.raised", "A quick second press is ignored, so a double tap won't flip it back"),
                      ("macwindow", "Works when Grok Bot or Hey Grok is in front, and brings Grok Bot forward"),
                      ("play.circle", "\"Start voice when the Call key opens Grok\" can make it only bring Grok forward")]),
    TourPage(image: nil, symbol: "mic.fill", title: "The Mute key controls your microphone",
             body: "The Mute key defaults to F5 and can be changed in Settings. Clicking the menu-bar icon does the same; right-click opens the menu.",
             points: [("hand.tap", "Tap the Mute key to mute or unmute"),
                      ("hand.point.up.left", "Hold the Mute key to talk while muted, then release to mute again")]),
    TourPage(image: "AppIconSource", symbol: nil, title: "The icon shows voice",
             body: "A green-to-red Grok face with a white microphone.",
             points: [("circle.fill", "Green means voice is on"),
                      ("circle.fill", "Red means voice is off"),
                      ("mic.fill", "The microphone means voice")]),
    TourPage(image: nil, symbol: "slider.horizontal.3", title: "Make it yours in Settings",
             body: "Each feature switches on and off on its own, and changes apply right away.",
             points: [("switch.2", "Turn the Call key, Mute key, push-to-talk or overlays off"),
                      ("keyboard", "Call key defaults to F4 and Mute key defaults to F5. In Settings you can assign a function key, an arrow key, Tab, or a key with modifiers"),
                      ("ear.badge.waveform", "\"Hey Grok\" starts a call, or unmutes when the mic is muted"),
                      ("timer", "Auto-close idle voice chats after 1, 5, 10, 15, 30, 45 or 60 minutes, or never"),
                      ("minus.rectangle", "Optional: minimize Grok after the Call key hangs up (off by default)"),
                      ("power", "Open at login. Reset to defaults restores auto-close to 15 minutes and the keys to F4 and F5")]),
]

struct TourView: View {
    @State var page: Int
    var finish: () -> Void = {}
    var skip: () -> Void = {}

    var body: some View {
        let p = tourPages[page]
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if page < tourPages.count - 1 {
                    Button("Skip", action: skip).buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(UI.secondary)
                }
            }
            .frame(height: 16)

            ZStack {
                if p.image != "LogoWithText" {
                    RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white.opacity(0.04))
                        .frame(width: 168, height: 168)
                }
                if let img = p.image {
                    BundledImage(name: img).frame(width: img == "LogoWithText" ? 176 : 132, height: img == "LogoWithText" ? 220 : 132)
                        .clipShape(RoundedRectangle(cornerRadius: img == "AppIconSource" ? 30 : 0, style: .continuous))
                } else if let sym = p.symbol {
                    Image(systemName: sym).font(.system(size: 64, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                }
            }
            .padding(.top, 8)

            if p.image != "LogoWithText" {
                Text(p.title).font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
                    .padding(.top, 24)
            }
            Text(p.body).font(.system(size: 13.5)).foregroundStyle(UI.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 440)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(p.points.enumerated()), id: \.offset) { i, pt in
                    HStack(spacing: 12) {
                        let tint: Color = (page == 4 && i == 0) ? UI.green : (page == 4 && i == 1) ? UI.red : UI.accent
                        Image(systemName: pt.0).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
                            .frame(width: 20)
                        Text(pt.1).font(.system(size: 13)).foregroundStyle(.white.opacity(0.88))
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 440)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(UI.card))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UI.cardStroke, lineWidth: 1))
            .padding(.top, 20)

            Spacer(minLength: 16)

            HStack {
                Button("Back") { if page > 0 { page -= 1 } }
                    .buttonStyle(.bordered).opacity(page > 0 ? 1 : 0).disabled(page == 0)
                Spacer()
                HStack(spacing: 6) {
                    ForEach(0..<tourPages.count, id: \.self) { i in
                        Circle().fill(i == page ? Color.white : Color.white.opacity(0.25)).frame(width: 6, height: 6)
                    }
                }
                Spacer()
                Button(page == tourPages.count - 1 ? "Open Settings" : "Next") {
                    if page < tourPages.count - 1 { page += 1 } else { finish() }
                }
                .buttonStyle(.borderedProminent).tint(UI.accent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 560, height: 640)
        .background(UI.bg)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Windows

final class WindowManager: NSObject, NSWindowDelegate {
    static let shared = WindowManager()
    var settingsWindow: NSWindow?
    var tourWindow: NSWindow?
    var statusTimer: Timer?

    func makeWindow<V: View>(_ view: V, title: String) -> NSWindow {
        let host = NSHostingController(rootView: view)
        let w = NSWindow(contentViewController: host)
        w.title = title
        w.styleMask = [.titled, .closable, .fullSizeContentView]
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.backgroundColor = NSColor(srgbRed: 0.09, green: 0.09, blue: 0.10, alpha: 1)
        w.appearance = NSAppearance(named: .darkAqua)
        w.center()
        w.delegate = self
        return w
    }

    func showSettings() {
        if settingsWindow == nil {
            settingsWindow = makeWindow(SettingsView(openTour: { WindowManager.shared.showTour() }), title: "Hey Grok Settings")
        }
        Settings.shared.refreshStatus()
        NSApp.activate(ignoringOtherApps: true)
        if let w = settingsWindow {
            // Keep the window inside the visible screen (clear of the menu bar and Dock) and center it there.
            let vf = (w.screen ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            var f = w.frame
            f.size.height = min(f.size.height, vf.height - 16)
            f.size.width = min(f.size.width, vf.width - 16)
            f.origin.x = vf.midX - f.size.width / 2
            f.origin.y = vf.midY - f.size.height / 2
            w.setFrame(f, display: true)
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        statusTimer?.invalidate()
        statusTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in Settings.shared.refreshStatus() }
    }

    func showTour() {
        tourWindow?.close()
        tourWindow = makeWindow(TourView(page: 0,
                                         finish: { WindowManager.shared.endTour() },
                                         skip: { WindowManager.shared.endTour() }), title: "Welcome to Hey Grok")
        NSApp.activate(ignoringOtherApps: true)
        tourWindow?.makeKeyAndOrderFront(nil)
    }

    func endTour() {
        Settings.shared.tourDone = true
        tourWindow?.close()
        showSettings()
    }

    func windowWillClose(_ n: Notification) {
        if let w = n.object as? NSWindow, w == tourWindow { Settings.shared.tourDone = true }
        if let w = n.object as? NSWindow, w == settingsWindow {
            statusTimer?.invalidate()
            HotkeyCapture.shared.cancel()
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem?
    var statusMenu: NSMenu?

    func applicationDidFinishLaunching(_ note: Notification) {
        let trusted = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        Settings.shared.accessibilityOK = trusted
        log("Grok Voice started" + (DRY ? " (dry mode)" : "") + "; accessibility=" + (trusted ? "granted" : "NOT granted"))
        wakeWordSelfCheck()
        WakeWord.shared.applySensitivity(Settings.shared.wakeSensitivity)
        Settings.shared.logStartupVoiceSettings()
        Hotkeys.shared.installHandler()
        Hotkeys.shared.apply()
        LiveBadge.shared.start()
        Settings.shared.applyLoginDefault()
        WakeWord.shared.update()
        for k in ["showLiveBadge", "badgeMicColor", "badgeSize", "badgeRelX", "badgeRelY", "badgePosition"] { UserDefaults.standard.removeObject(forKey: k) }
        KeyTap.start()

        // Menu-bar item: a slim text pill reading "Grok". Green while the mic is live, red while muted,
        // normal menu-bar text color when no call is active.
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        setMenuBarTitle(item.button, state: .none)
        let menu = NSMenu()
        menu.delegate = self
        statusMenu = menu
        item.button?.target = self
        item.button?.action = #selector(statusClicked(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
        LiveBadge.shared.statusButton = item.button
        LiveBadge.shared.menuNeedsRefresh = true
        LiveBadge.shared.refreshSoon()
        rebuildMenu(menu)

        if !Settings.shared.tourDone {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { WindowManager.shared.showTour() }
        }
    }

    // Plain click during a call toggles live/muted. Right-click, Control-click or Option-click,
    // or any click with no call, opens the menu.
    @objc func statusClicked(_ sender: Any?) {
        let ev = NSApp.currentEvent
        let mods = ev?.modifierFlags.intersection([.control, .option, .command, .shift]) ?? []
        let right = ev?.type == .rightMouseUp
        LiveBadge.shared.poll()
        if !right && mods.isEmpty && LiveBadge.shared.state != .none {
            MicKey.shared.clickToggle()
            return
        }
        guard let item = statusItem, let menu = statusMenu else { return }
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    func menuWillOpen(_ menu: NSMenu) {
        Settings.shared.refreshStatus()
        rebuildMenu(menu)
    }

    func rebuildMenu(_ menu: NSMenu) {
        let s = Settings.shared
        menu.removeAllItems()
        let head = NSMenuItem(title: "Hey Grok", action: nil, keyEquivalent: "")
        head.image = bundledImage("AppIconSource").map { i -> NSImage in
            let c = NSImage(size: NSSize(width: 16, height: 16)); c.lockFocus()
            i.draw(in: NSRect(x: 0, y: 0, width: 16, height: 16)); c.unlockFocus(); return c
        }
        menu.addItem(head)
        func state(_ title: String, on: Bool, symbol: String) {
            let it = NSMenuItem(title: title + (on ? "  ·  On" : "  ·  Off"), action: nil, keyEquivalent: "")
            let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            img?.isTemplate = true
            it.image = img
            menu.addItem(it)
        }
        state("Call key \(s.callKey.displayName)", on: s.f4Enabled, symbol: "waveform")
        state("Mute key \(s.muteKey.displayName)", on: s.f5Enabled, symbol: s.f5Enabled ? "mic" : "mic.slash")
        if !s.accessibilityOK {
            let warn = NSMenuItem(title: "Accessibility not granted", action: #selector(openAccessibility), keyEquivalent: "")
            warn.target = self
            warn.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            menu.addItem(warn)
        }
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        settings.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        menu.addItem(settings)
        let tour = NSMenuItem(title: "Show Tour", action: #selector(openTour), keyEquivalent: "")
        tour.target = self
        tour.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        menu.addItem(tour)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Hey Grok", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc func openSettings() { WindowManager.shared.showSettings() }
    @objc func openTour() { WindowManager.shared.showTour() }
    @objc func openAccessibility() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Snapshots

@MainActor
func renderPNG<V: View>(_ view: V, to path: String) -> Bool {
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    guard let img = renderer.nsImage, let tiff = img.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff), let data = rep.representation(using: .png, properties: [:]) else { return false }
    return (try? data.write(to: URL(fileURLWithPath: path))) != nil
}

@MainActor
func renderSnapshots(_ dir: String) -> Bool {
    var ok = true
    let o = Overlay()
    ok = o.snapshotGrok(on: true, to: dir + "/overlay-on.png") && ok
    ok = o.snapshotGrok(on: false, to: dir + "/overlay-off.png") && ok
    ok = o.snapshotMic(muted: false, sublabel: nil, to: dir + "/overlay-mic-live.png") && ok
    ok = o.snapshotMic(muted: true, sublabel: nil, to: dir + "/overlay-mic-muted.png") && ok
    ok = o.snapshotMic(muted: false, sublabel: "PUSH TO TALK", to: dir + "/overlay-mic-ptt.png") && ok
    ok = o.snapshotMic(muted: true, sublabel: nil, to: dir + "/overlay-mic-ptt-release.png") && ok
    Settings.shared.refreshStatus()
    ok = renderPNG(SettingsView(snapshotLayout: true), to: dir + "/settings.png") && ok
    ok = renderPNG(SettingsView(previewWarning: true, snapshotLayout: true), to: dir + "/settings-f4f5-warning.png") && ok
    ok = renderPNG(F4F5WarningView(confirm: {}, cancel: {}), to: dir + "/f4f5-warning.png") && ok
    for i in 0..<tourPages.count {
        ok = renderPNG(TourView(page: i), to: dir + "/tour-\(i + 1).png") && ok
    }
    let del = AppDelegate()
    ok = renderMenuPNG(del, to: dir + "/menu.png") && ok
    let lb = LiveBadgeView()
    lb.muted = false
    if let d = lb.png(size: 30) { try? d.write(to: URL(fileURLWithPath: dir + "/grok-live-pill-live.png")) } else { ok = false }
    lb.muted = true
    if let d = lb.png(size: 30) { try? d.write(to: URL(fileURLWithPath: dir + "/grok-live-pill-muted.png")) } else { ok = false }
    return ok
}

extension Overlay {
    func snapshotGrok(on: Bool, to path: String) -> Bool {
        let view = BotLogoView(frame: NSRect(x: 0, y: 0, width: 340, height: 300))
        view.on = on
        guard let d = pngData(view) else { return false }
        return (try? d.write(to: URL(fileURLWithPath: path))) != nil
    }
    func snapshotMic(muted: Bool, sublabel: String?, to path: String) -> Bool {
        let view = MicOverlayView(frame: NSRect(x: 0, y: 0, width: 340, height: 300))
        view.muted = muted; view.sublabel = sublabel
        guard let d = pngData(view) else { return false }
        return (try? d.write(to: URL(fileURLWithPath: path))) != nil
    }
}

// Draws the status menu items into a PNG (menus can't be opened without showing UI).
@MainActor
func renderMenuPNG(_ del: AppDelegate, to path: String) -> Bool {
    let menu = NSMenu()
    del.rebuildMenu(menu)
    let titles = menu.items.map { $0.isSeparatorItem ? nil : $0.title }
    let font = NSFont.menuFont(ofSize: 13)
    let menuW: CGFloat = 260
    let menuH = titles.reduce(CGFloat(12)) { $0 + ($1 == nil ? 11 : 24) }
    let barH: CGFloat = 26
    let W = menuW + 32, H = barH + menuH + 24
    let img = NSImage(size: NSSize(width: W, height: H))
    img.lockFocus()
    NSColor(white: 0.16, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    NSColor(white: 0.10, alpha: 1).setFill(); NSRect(x: 0, y: H - barH, width: W, height: barH).fill()
    if let icon = bundledImage("AppIconSource") {
        icon.draw(in: NSRect(x: W - 16 - 18, y: H - barH + 4, width: 18, height: 18))
    }
    let mx: CGFloat = W - 16 - menuW, my: CGFloat = 12
    let panel = NSBezierPath(roundedRect: NSRect(x: mx, y: my, width: menuW, height: menuH), xRadius: 8, yRadius: 8)
    NSColor(white: 0.20, alpha: 1).setFill(); panel.fill()
    NSColor(white: 1, alpha: 0.12).setStroke(); panel.stroke()
    var y = my + menuH - 6
    for item in menu.items {
        if item.isSeparatorItem {
            y -= 11
            NSColor(white: 1, alpha: 0.15).setFill()
            NSRect(x: mx + 10, y: y + 5, width: menuW - 20, height: 1).fill()
            continue
        }
        y -= 24
        var tx = mx + 12
        if let ic = item.image {
            let tinted = ic.copy() as! NSImage
            tinted.draw(in: NSRect(x: tx, y: y + 4, width: 16, height: 16))
        }
        tx += 24
        let dim = item.action == nil && item.title != "Hey Grok"
        let str = NSAttributedString(string: item.title, attributes: [.font: item.title == "Hey Grok" ? NSFont.boldSystemFont(ofSize: 13) : font,
                                                                   .foregroundColor: dim ? NSColor(white: 0.72, alpha: 1) : NSColor.white])
        str.draw(at: NSPoint(x: tx, y: y + 4))
        if !item.keyEquivalent.isEmpty {
            let k = NSAttributedString(string: (item.keyEquivalentModifierMask.contains(.command) ? "⌘" : "") + item.keyEquivalent.uppercased(),
                                       attributes: [.font: font, .foregroundColor: NSColor(white: 0.6, alpha: 1)])
            k.draw(at: NSPoint(x: mx + menuW - 12 - k.size().width, y: y + 4))
        }
    }
    img.unlockFocus()
    guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
          let data = rep.representation(using: .png, properties: [:]) else { return false }
    return (try? data.write(to: URL(fileURLWithPath: path))) != nil
}

// Copy the app icon PNG into Resources under a stable name.
// (build.sh copies grok-voice-icon-1024.png as AppIconSource.png)

if let dir = SNAPSHOT {
    MainActor.assumeIsolated {
        let ok = renderSnapshots(dir)
        print("snapshots written: \(ok)")
        exit(ok ? 0 : 1)
    }
}

if args.contains("--f4test") {   // run the F4 path once (add --dry to press nothing), then exit
    DispatchQueue.main.asyncAfter(deadline: .now() + 16.5) { exit(0) }
    DispatchQueue.main.async { onGrokKey() }
    RunLoop.main.run()
}

if MICSTATE {
    print("frontmost: \(frontmostID())  grokFrontmost=\(grokIsFrontmost())")
    print("grok mic: " + describeMic(readGrokMic()))
    let (_, voice) = (findMuteToggle(), findVoiceButton()?.label ?? "none")
    print("voice button: \(voice)")
    exit(0)
}

if PROBE {
    print("probe: accessibility=\(AXIsProcessTrusted())")
    if let hit = findVoiceButton() { print("probe voice target: \(hit.label)") }
    else { print("probe voice target: none found" + (grokBotApp() == nil ? " (Grok Bot not running)" : "")) }
    if let dev = defaultInputDevice() { print("probe mic muted: \(isMuted(dev)), volume: \(inputVolume(dev) ?? -1)") }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
