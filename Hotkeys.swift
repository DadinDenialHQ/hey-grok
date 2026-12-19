import AppKit
import ApplicationServices
import Carbon.HIToolbox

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

    // Codes this assignment listens for. F4/F5 keep both the media-key and plain-key forms.
    var matchCodes: Set<Int64> {
        if keyCode == KEY_F4 || keyCode == KEY_SPOTLIGHT { return [KEY_F4, KEY_SPOTLIGHT] }
        if keyCode == KEY_F5 || keyCode == KEY_DICTATION { return [KEY_F5, KEY_DICTATION] }
        return [keyCode]
    }

    // Every assigned key uses the same rule. Spotlight and Dictation are aliases of F4 and F5.
    func matches(code: Int64, flags: CGEventFlags) -> Bool {
        guard matchCodes.contains(code) else { return false }
        let chord = flags.rawValue & HOTKEY_CHORD_MASK
        // Default F4/F5: the media-key alias matches even with modifiers, same as before.
        if modifiers == 0 && (keyCode == KEY_F4 || keyCode == KEY_SPOTLIGHT) && code == KEY_SPOTLIGHT { return true }
        if modifiers == 0 && (keyCode == KEY_F5 || keyCode == KEY_DICTATION) && code == KEY_DICTATION { return true }
        // Plain F4/F5: holding Fn, Command, Control, Option or Shift keeps the key normal.
        if modifiers == 0 && (keyCode == KEY_F4 || keyCode == KEY_F5 || keyCode == KEY_SPOTLIGHT || keyCode == KEY_DICTATION) {
            let plain: CGEventFlags = [.maskSecondaryFn, .maskCommand, .maskControl, .maskAlternate, .maskShift]
            return flags.intersection(plain).isEmpty
        }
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
        KeyTapStateStore.shared.refreshFromMain()
        log("hotkey: recording \(slot) key")
    }

    func cancel() {
        guard slot != nil else { return }
        slot = nil
        Settings.shared.recordingSlot = nil
        Settings.shared.hotkeyAssignNote = ""
        removeLocalMonitor()
        KeyTapStateStore.shared.refreshFromMain()
        log("hotkey: recording cancelled")
    }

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
            KeyTapStateStore.shared.refreshFromMain()
        }
    }
}

// Snapshot of key policy, written on the main thread and read from the event tap.
struct KeyTapSnapshot {
    var recording = false
    var callEnabled = true
    var muteEnabled = true
    var allowInOtherApps = false
    var grokOrHeyGrokFront = false
    var callActive = false
    var callKey = AssignedHotkey.defaultCall
    var muteKey = AssignedHotkey.defaultMute
    var muteUsesDictation = true
}

final class KeyTapStateStore {
    static let shared = KeyTapStateStore()
    private let lock = NSLock()
    private var snap = KeyTapSnapshot()

    func refreshFromMain() {
        let s = Settings.shared
        var next = KeyTapSnapshot()
        next.recording = HotkeyCapture.shared.isRecording
        next.callEnabled = s.callKeyEnabled
        next.muteEnabled = s.muteKeyEnabled
        next.allowInOtherApps = s.allowInOtherApps
        next.grokOrHeyGrokFront = grokOrHeyGrokIsFrontmost()
        next.callActive = LiveBadge.shared.state != .none
        next.callKey = s.callKey
        next.muteKey = s.muteKey
        next.muteUsesDictation = s.muteKey.matchCodes.contains(KEY_DICTATION)
        lock.lock(); snap = next; lock.unlock()
    }

    func current() -> KeyTapSnapshot {
        lock.lock(); defer { lock.unlock() }
        return snap
    }
}

enum RawKey { case call, mute }

func classifyKey(_ type: CGEventType, _ e: CGEvent, policy: KeyTapSnapshot) -> RawKey? {
    guard type == .keyDown || type == .keyUp else { return nil }
    let code = e.getIntegerValueField(.keyboardEventKeycode)
    let f = e.flags
    if policy.callKey.matches(code: code, flags: f) { return .call }
    if policy.muteKey.matches(code: code, flags: f) { return .mute }
    return nil
}

// One policy for swallow, pass-through, and Carbon duplicate suppression.
enum KeyDisposition {
    case pass
    case swallow
    case fireCall
    case fireMuteDown
    case fireMuteUp
}

// Documented NSSystemDefined aux keys (ev_keymap.h 0...23): volume, brightness, eject,
// Launchpad, play, and the rest. The dictation/mic key itself is keyCode 176. A companion
// aux event, when the keyboard sends one, is not one of those documented types.
let DOCUMENTED_AUX_KEY_TYPES: Set<Int> = Set(0...23)
let MUTE_SWALLOW_TIMEOUT: TimeInterval = 1.0

func isDictationAuxKeyType(_ keyType: Int) -> Bool {
    !DOCUMENTED_AUX_KEY_TYPES.contains(keyType)
}

func decideKey(_ type: CGEventType, event: CGEvent, policy: KeyTapSnapshot, muteSwallowing: Bool, carbonAt: Date) -> (KeyDisposition, Bool) {
    guard let k = classifyKey(type, event, policy: policy) else { return (.pass, muteSwallowing) }
    let code = event.getIntegerValueField(.keyboardEventKeycode)
    let isDown = type == .keyDown
    let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
    var swallowing = muteSwallowing

    // The dictation key always stays in this app while it is the Mute key. Passing it through opens Siri.
    if k == .mute && code == KEY_DICTATION {
        guard policy.muteEnabled else { return (.pass, swallowing) }
        if isDown {
            if isRepeat { return (.swallow, true) }
            swallowing = true
            if !policy.callActive {
                log("mute key ignored (no call)")
                return (.swallow, swallowing)
            }
            if Date().timeIntervalSince(carbonAt) < 0.4 { return (.swallow, swallowing) }
            return (.fireMuteDown, swallowing)
        }
        if policy.callActive && Date().timeIntervalSince(carbonAt) >= 0.4 {
            return (.fireMuteUp, false)
        }
        return (.swallow, false)
    }

    if !policy.allowInOtherApps && !policy.grokOrHeyGrokFront {
        return (.pass, false)
    }

    switch k {
    case .call:
        guard policy.callEnabled else { return (.pass, swallowing) }
        if isDown && !isRepeat { return (.fireCall, swallowing) }
        return (.swallow, swallowing)
    case .mute:
        guard policy.muteEnabled else { return (.pass, swallowing) }
        if isDown {
            if !isRepeat {
                swallowing = policy.callActive
                if !swallowing { return (.pass, false) }
                if Date().timeIntervalSince(carbonAt) < 0.4 { return (.swallow, swallowing) }
                return (.fireMuteDown, swallowing)
            }
            if !swallowing { return (.pass, swallowing) }
            return (.swallow, swallowing)
        }
        if !swallowing { return (.pass, swallowing) }
        if Date().timeIntervalSince(carbonAt) >= 0.4 { return (.fireMuteUp, false) }
        return (.swallow, false)
    }
}

// System aux keys: pass volume, play, brightness, eject, Launchpad, and every other documented type.
// Swallow only the dictation/mic companion type, and only while the Mute key is assigned to dictation.
func decideAuxKey(keyType: Int, down: Bool, policy: KeyTapSnapshot, muteSwallowing: Bool) -> (KeyDisposition, Bool) {
    if policy.recording { return (.swallow, muteSwallowing) }
    guard policy.muteEnabled && policy.muteUsesDictation && isDictationAuxKeyType(keyType) else {
        return (.pass, muteSwallowing)
    }
    if down {
        log("Mute system key swallowed keyType=\(keyType) down")
        return (.swallow, true)
    }
    log("Mute system key swallowed keyType=\(keyType) up")
    return (.swallow, false)
}

// MARK: - Raw key capture (no Karabiner needed)

var keyTapPort: CFMachPort?
var keyTapSeen = Set<String>()
var f5Swallowing = false
var f5SwallowingAt = Date.distantPast
var f5EventTapAt = Date.distantPast
var f5CarbonAt = Date.distantPast

func logRawKeyOnce(_ msg: String) {
    if keyTapSeen.insert(msg).inserted { log("raw key seen: " + msg) }
}

func noteMuteSwallowing(_ swallowing: Bool) {
    if swallowing && !f5Swallowing { f5SwallowingAt = Date() }
    if swallowing && MicKey.shared.down { f5SwallowingAt = Date() }
    f5Swallowing = swallowing
}

func resetStuckMuteSwallow() {
    guard f5Swallowing else { return }
    if MicKey.shared.down {
        f5SwallowingAt = Date()
        return
    }
    if Date().timeIntervalSince(f5SwallowingAt) >= MUTE_SWALLOW_TIMEOUT {
        f5Swallowing = false
        log("mute key swallow reset (no up within 1 s)")
    }
}

let keyTapCallback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let p = keyTapPort { CGEvent.tapEnable(tap: p, enable: true) }
        log("key tap re-enabled after \(type == .tapDisabledByTimeout ? "timeout" : "user input")")
        return Unmanaged.passUnretained(event)
    }
    resetStuckMuteSwallow()
    let policy = KeyTapStateStore.shared.current()
    if type.rawValue == 14 {   // NSSystemDefined (media keys)
        if let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 {
            let data1 = ns.data1
            let keyType = Int((data1 & 0xFFFF0000) >> 16)
            let down = ((data1 & 0xFF00) >> 8) == 0x0A
            let (disposition, swallowing) = decideAuxKey(keyType: keyType, down: down, policy: policy, muteSwallowing: f5Swallowing)
            noteMuteSwallowing(swallowing)
            if disposition == .pass {
                logRawKeyOnce("system-defined keyType=\(keyType)" + (down ? " down" : " up"))
                return Unmanaged.passUnretained(event)
            }
            return nil
        }
        return Unmanaged.passUnretained(event)
    }
    let code = event.getIntegerValueField(.keyboardEventKeycode)
    if code >= 128 || code == KEY_F4 || code == KEY_F5 {
        logRawKeyOnce("keyCode=\(code) \(type == .keyDown ? "down" : "up") flags=0x\(String(event.flags.rawValue, radix: 16))")
    }
    if policy.recording && (type == .keyDown || type == .keyUp) {
        if type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            let flags = event.flags
            DispatchQueue.main.async { HotkeyCapture.shared.consider(code: code, flags: flags) }
        }
        return nil
    }
    let (disposition, swallowing) = decideKey(type, event: event, policy: policy, muteSwallowing: f5Swallowing, carbonAt: f5CarbonAt)
    noteMuteSwallowing(swallowing)
    switch disposition {
    case .pass:
        return Unmanaged.passUnretained(event)
    case .swallow:
        return nil
    case .fireCall:
        let name = policy.callKey.displayName
        DispatchQueue.main.async { log("call key \(name) (raw keyCode \(code))"); onGrokKey() }
        return nil
    case .fireMuteDown:
        f5EventTapAt = Date()
        let name = policy.muteKey.displayName
        DispatchQueue.main.async { log("mute key \(name) down (raw keyCode \(code))"); MicKey.shared.onPress() }
        return nil
    case .fireMuteUp:
        log("mute key up swallowed (raw keyCode \(code))")
        DispatchQueue.main.async { MicKey.shared.onRelease() }
        return nil
    }
}

enum KeyTap {
    static var on: Bool { keyTapPort.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    static func start() {
        guard keyTapPort == nil else { return }
        KeyTapStateStore.shared.refreshFromMain()
        let listen = CGPreflightListenEventAccess()
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << 14)
        guard let port = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: keyTapCallback, userInfo: nil) else {
            log("event tap NOT on (tapCreate failed; inputMonitoring=\(listen ? "granted" : "NOT granted"), accessibility=\(AXIsProcessTrusted() ? "granted" : "NOT granted"))")
            if !listen { _ = CGRequestListenEventAccess() }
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

// MARK: - Carbon fallback hotkeys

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
                    if Date().timeIntervalSince(f5EventTapAt) < 0.4 {
                        log("Cmd+Shift+0 ignored (mute key event tap already handled this press)")
                        break
                    }
                    if LiveBadge.shared.state == .none {
                        if !released { log("Mute key ignored (no call)") }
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

    func apply() {
        guard handlerInstalled else { return }
        let sig = OSType(0x47525643) // 'GRVC'
        if Settings.shared.callKeyEnabled && f18 == nil {
            let st = RegisterEventHotKey(UInt32(kVK_F18), 0, EventHotKeyID(signature: sig, id: 1), GetApplicationEventTarget(), 0, &f18)
            log(st == noErr ? "Call key (F18) hotkey on" : "could not register F18 hotkey: \(st)")
        } else if !Settings.shared.callKeyEnabled, let r = f18 {
            UnregisterEventHotKey(r); f18 = nil; log("Call key (F18) hotkey off")
        }
        if Settings.shared.muteKeyEnabled && f5combo == nil {
            let mods = UInt32(cmdKey | shiftKey)
            let st = RegisterEventHotKey(UInt32(kVK_ANSI_0), mods, EventHotKeyID(signature: sig, id: 2), GetApplicationEventTarget(), 0, &f5combo)
            log(st == noErr ? "Mute key (Cmd+Shift+0) hotkey on" : "could not register Cmd+Shift+0 hotkey: \(st)")
        } else if !Settings.shared.muteKeyEnabled, let r = f5combo {
            UnregisterEventHotKey(r); f5combo = nil; log("Mute key (Cmd+Shift+0) hotkey off")
        }
        KeyTapStateStore.shared.refreshFromMain()
    }
}
