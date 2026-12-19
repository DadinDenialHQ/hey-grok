import AppKit
import ApplicationServices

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

func grokIsFrontmost() -> Bool {
    NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.anysphere.sand"
}

// Call and Mute keys always act while Grok Bot or Hey Grok (including its Settings window) is the front app.
func grokOrHeyGrokIsFrontmost() -> Bool {
    let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    return id == "com.anysphere.sand" || id == "com.dreyhicks.grokvoice"
}

func frontmostID() -> String {
    NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "unknown"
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

func buttonEnabled(_ el: AXUIElement) -> Bool {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, kAXEnabledAttribute as CFString, &v) == .success, let v else { return true }
    return (v as? Bool) ?? true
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

// One press helper for start, hang up, mute, unmute, and wake-word unmute.
// kAXPosition is already in CGEvent's global top-left coordinates. Do not flip Y.
@discardableResult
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

@discardableResult
func press(_ el: AXUIElement) -> Bool {
    if DRY { log("  (dry) not pressed"); return true }
    let r = AXUIElementPerformAction(el, kAXPressAction as CFString)
    if r != .success { log("  AXPress failed: \(r.rawValue)"); return false }
    return true
}

struct ButtonHit { let el: AXUIElement; let label: String }
struct MuteHit { let el: AXUIElement; let label: String; let value: String; let role: String }
enum GrokMicState { case live, muted }
enum CallState { case none, live, muted }

struct AXControl {
    let el: AXUIElement
    let role: String
    let title: String
    let desc: String
    let help: String
    let identifier: String
    let value: String
    let hidden: Bool
    let frame: CGRect?
    let actions: [String]

    var names: [String] {
        [title, desc, help, identifier].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    var primaryLabel: String {
        if !title.isEmpty { return title }
        if !desc.isEmpty { return desc }
        if !help.isEmpty { return help }
        return identifier
    }

    var blob: String { names.joined(separator: " ").lowercased() }

    var hasClickableFrame: Bool {
        guard let frame else { return false }
        return frame.width > 1 && frame.height > 1
    }
}

// One Accessibility read of Grok Bot. Call key, Mute key, menu bar, wake word, and auto-close share this.
struct GrokSnapshot {
    var running: Bool
    var hangUp: AXControl?
    var startVoice: AXControl?
    var startVoiceExact: Bool
    var mute: MuteHit?
    var sendButton: AXControl?
    var messageBarHasText: Bool
    var messageBarPreview: String
    var messageBar: AXUIElement? = nil
    var messageBarValue: String = ""
    var candidates: [String]
    var nodesWalked: Int

    var callUp: Bool { hangUp != nil || mute != nil }

    var callState: CallState {
        guard running, callUp else { return .none }
        if mute?.label == "Unmute" { return .muted }
        return .live
    }

    var voiceAction: ButtonHit? {
        if let hangUp { return ButtonHit(el: hangUp.el, label: "Hang up") }
        if let startVoice {
            let label = startVoiceExact ? "Start voice chat" : startVoice.primaryLabel
            return ButtonHit(el: startVoice.el, label: label)
        }
        return nil
    }

    var micRead: (GrokMicState, MuteHit)? {
        guard let mute else { return nil }
        return (mute.label == "Unmute" ? .muted : .live, mute)
    }

    func logSummary(prefix: String) {
        let start: String
        if let startVoice {
            let name = startVoiceExact ? "Start voice chat" : "alternate \"\(startVoice.primaryLabel)\""
            let vis = startVoice.hidden ? "hidden" : (startVoice.hasClickableFrame ? "visible" : "no-frame")
            start = "\(name) \(startVoice.role) \(vis)"
        } else {
            start = "none"
        }
        let hang = hangUp == nil ? "none" : "Hang up"
        let mic = mute.map { "\($0.label) (\($0.role))" } ?? "none"
        let send = sendButton.map { $0.primaryLabel.isEmpty ? $0.role : $0.primaryLabel } ?? "none"
        let typed = messageBarHasText ? "yes \"\(messageBarPreview)\"" : "no"
        log("\(prefix): hangUp=\(hang) start=\(start) mute=\(mic) send=\(send) typedText=\(typed) nodes=\(nodesWalked)")
        if hangUp == nil && startVoice == nil && !candidates.isEmpty {
            log("\(prefix) candidates: \(candidates.prefix(16).joined(separator: " | "))")
        }
    }
}

func normalizedAXName(_ s: String) -> String {
    s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
}

func namesContain(_ names: [String], _ exact: String) -> Bool {
    let want = exact.lowercased()
    return names.contains { normalizedAXName($0) == want }
}

// Composer controls are small round buttons (28x28 in the dump). Anything bigger is a message, card, or row.
let MAX_CONTROL_SIDE: CGFloat = 80

func isSmallControl(_ c: AXControl) -> Bool {
    guard let f = c.frame else { return false }
    return f.width > 1 && f.height > 1 && f.width <= MAX_CONTROL_SIDE && f.height <= MAX_CONTROL_SIDE
}

// Window controls must be a real AXButton with a small frame. Menu bar items are AXMenuItem (often 0x0 until opened).
func isControlElement(_ c: AXControl, inMenu: Bool) -> Bool {
    if inMenu { return c.role == "AXMenuItem" }
    return c.role == (kAXButtonRole as String) && isSmallControl(c)
}

// Match only title, description, help, or identifier, exactly. Never AXValue (message text) and never a substring.
func isMuteControlElement(_ c: AXControl, inMenu: Bool) -> Bool {
    if inMenu { return c.role == "AXMenuItem" }
    let ok = c.role == (kAXCheckBoxRole as String) || c.role == (kAXButtonRole as String) || c.role == "AXCheckBox" || c.role == "AXToggle"
    return ok && isSmallControl(c)
}

func isHangUpControl(_ c: AXControl, inMenu: Bool = false) -> Bool {
    isControlElement(c, inMenu: inMenu) && (namesContain(c.names, "Hang up") || namesContain(c.names, "Hangup") || namesContain(c.names, "End call"))
}

func isExactStartVoice(_ c: AXControl, inMenu: Bool = false) -> Bool {
    isControlElement(c, inMenu: inMenu) && namesContain(c.names, "Start voice chat")
}

func isMuteName(_ names: [String]) -> String? {
    if namesContain(names, "Unmute") { return "Unmute" }
    if namesContain(names, "Mute") { return "Mute" }
    return nil
}

// Grok labels its send button "Send message". With text in the bar it replaces "Start voice chat".
func isSendControl(_ c: AXControl) -> Bool {
    isControlElement(c, inMenu: false)
        && (namesContain(c.names, "Send message") || namesContain(c.names, "Send") || c.identifier.lowercased() == "send")
}

func isPressableRole(_ role: String) -> Bool {
    role == kAXButtonRole || role == kAXCheckBoxRole || role == "AXRadioButton" || role == "AXPopUpButton"
        || role == "AXMenuButton" || role == "AXMenuItem"
}

func axActions(_ el: AXUIElement) -> [String] {
    var v: CFArray?
    guard AXUIElementCopyActionNames(el, &v) == .success, let arr = v as? [String] else { return [] }
    return arr
}

func axFrame(_ el: AXUIElement) -> CGRect? {
    guard let origin = axCGPoint(el, kAXPositionAttribute), let size = axCGSize(el, kAXSizeAttribute) else { return nil }
    return CGRect(origin: origin, size: size)
}

func readAXControl(_ el: AXUIElement) -> AXControl {
    var value = ""
    var v: CFTypeRef?
    if AXUIElementCopyAttributeValue(el, kAXValueAttribute as CFString, &v) == .success, let v { value = "\(v)" }
    return AXControl(
        el: el,
        role: axString(el, kAXRoleAttribute) ?? "",
        title: axString(el, kAXTitleAttribute) ?? "",
        desc: axString(el, kAXDescriptionAttribute) ?? "",
        help: axString(el, kAXHelpAttribute as String) ?? "",
        identifier: axString(el, kAXIdentifierAttribute as String) ?? "",
        value: value,
        hidden: axBool(el, kAXHiddenAttribute as String),
        frame: axFrame(el),
        actions: axActions(el)
    )
}

func axMenuBar(_ root: AXUIElement) -> AXUIElement? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(root, kAXMenuBarAttribute as CFString, &v) == .success, let v else { return nil }
    guard CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
}

func isMessageBar(_ c: AXControl) -> Bool {
    let role = c.role
    guard role == kAXTextAreaRole as String || role == kAXTextFieldRole as String || role == "AXTextArea" || role == "AXTextField" else { return false }
    // Only the composer (AXTextArea "Prompt"). Other fields, like the "Bot name" field in the details panel, are not the message bar.
    return namesContain([c.desc, c.title, c.help], "Prompt")
}

func messageBarText(from c: AXControl) -> String? {
    guard isMessageBar(c) else { return nil }
    let text = c.value.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty { return nil }
    return text
}

// Walk Grok once (app root, then windows if needed) and collect call, mic, start, hang up, Send, and the message bar.
func readGrokSnapshot() -> GrokSnapshot {
    guard grokBotApp() != nil, let root = grokRoot() else {
        return GrokSnapshot(running: false, hangUp: nil, startVoice: nil, startVoiceExact: false, mute: nil,
                            sendButton: nil, messageBarHasText: false, messageBarPreview: "", candidates: [], nodesWalked: 0)
    }
    var hangUp: AXControl?
    var exactStart: AXControl?
    var mute: MuteHit?
    var send: AXControl?
    var messageText = ""
    var messageBarEl: AXUIElement?
    var messageBarRaw = ""
    var candidates: [String] = []
    var n = 0

    var inMenu = false

    func consider(_ el: AXUIElement) {
        let c = readAXControl(el)
        if hangUp == nil && isHangUpControl(c, inMenu: inMenu) { hangUp = c }
        if exactStart == nil && isExactStartVoice(c, inMenu: inMenu) { exactStart = c }
        if send == nil && !inMenu && isSendControl(c) { send = c }
        // Grok's in-call mic toggle is an AXCheckBox (as in 1.2.5), or an AXButton / AXToggle.
        if mute == nil, isMuteControlElement(c, inMenu: inMenu), let label = isMuteName(c.names) {
            mute = MuteHit(el: el, label: label, value: c.value, role: c.role)
        }
        if isMessageBar(c), messageBarEl == nil {
            messageBarEl = el
            messageBarRaw = c.value
            if let text = messageBarText(from: c) { messageText = text }
        }
        if candidates.count < 32, !inMenu, c.role == (kAXButtonRole as String), isSmallControl(c) {
            let name = c.primaryLabel.isEmpty ? "(unnamed)" : c.primaryLabel
            candidates.append("\(c.role):\(name)")
        }
    }

    // The chat transcript holds message bubbles whose text can repeat button names. Never look inside it.
    func isTranscript(_ el: AXUIElement) -> Bool {
        let d = axString(el, kAXDescriptionAttribute) ?? ""
        let t = axString(el, kAXTitleAttribute) ?? ""
        return d == "Conversation transcript" || t == "Conversation transcript"
    }

    func walk(_ el: AXUIElement, _ depth: Int) {
        if depth > 40 || n > 4000 { return }
        if depth > 0 && isTranscript(el) { return }
        n += 1
        consider(el)
        for child in axChildren(el) { walk(child, depth + 1) }
    }

    walk(root, 0)
    if hangUp == nil && exactStart == nil && mute == nil {
        n = 0
        for w in axWindows(root) {
            walk(w, 1)
            if hangUp != nil { break }
        }
    }
    // Start voice chat has no keybinding. Check the menu bar only for a real "Start voice chat" menu item.
    if exactStart == nil, let menu = axMenuBar(root) {
        inMenu = true
        walk(menu, 1)
        inMenu = false
    }

    // No loose fallback: when the bar has text, Grok swaps "Start voice chat" for "Send message", and nothing else starts a call.
    let start = exactStart
    let preview = String(messageText.prefix(40))
    return GrokSnapshot(
        running: true,
        hangUp: hangUp,
        startVoice: start,
        startVoiceExact: start != nil,
        mute: mute,
        sendButton: send,
        messageBarHasText: !messageText.isEmpty,
        messageBarPreview: preview,
        messageBar: messageBarEl,
        messageBarValue: messageBarRaw,
        candidates: candidates,
        nodesWalked: n
    )
}

func findVoiceButton() -> ButtonHit? { readGrokSnapshot().voiceAction }
func findMuteToggle() -> MuteHit? { readGrokSnapshot().mute }

func readCallState() -> CallState { readGrokSnapshot().callState }

func readGrokMic() -> (GrokMicState, MuteHit)? { readGrokSnapshot().micRead }

func describeMic(_ r: (GrokMicState, MuteHit)?) -> String {
    guard let (st, hit) = r else { return grokBotApp() == nil ? "no mute button (Grok Bot not running)" : "no mute button found" }
    return "\(st == .muted ? "muted" : "live") (button \"\(hit.label)\", \(hit.role), value=\(hit.value))"
}

// A call is up once Hang up is showing, or the in-call mic button exists, even if the
// Start voice chat label has not flipped yet.
func voiceAppearsOn() -> Bool { readGrokSnapshot().callUp }
func voiceAppearsOff() -> Bool { !readGrokSnapshot().callUp }
