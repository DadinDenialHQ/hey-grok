import AppKit
import ApplicationServices

// Starting voice while the message bar has typed text.
// Grok swaps "Start voice chat" for "Send message" once the bar has text, so the typed text is set aside,
// "Start voice chat" is pressed, and the text goes back into the bar once the call is live.
// The text is never sent: Send and Return are never pressed.
// Accessibility sets the Prompt bar when it can. The clipboard is used only if that set fails.

struct SavedPasteboardItem {
    var entries: [(NSPasteboard.PasteboardType, Data)]
}

func pasteboardItemData(_ item: NSPasteboardItem, _ type: NSPasteboard.PasteboardType) -> Data? {
    if let data = item.data(forType: type) { return data }
    if let string = item.string(forType: type) { return string.data(using: .utf8) }
    if let plist = item.propertyList(forType: type) {
        return try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
    }
    return nil
}

func savePasteboard() -> [SavedPasteboardItem] {
    let pb = NSPasteboard.general
    return (pb.pasteboardItems ?? []).map { item in
        var entries: [(NSPasteboard.PasteboardType, Data)] = []
        for type in item.types {
            if let data = pasteboardItemData(item, type) {
                entries.append((type, data))
            } else {
                log("  typed text: clipboard type \(type.rawValue) had no data to save")
            }
        }
        return SavedPasteboardItem(entries: entries)
    }
}

func restorePasteboard(_ saved: [SavedPasteboardItem]) {
    let pb = NSPasteboard.general
    pb.clearContents()
    guard !saved.isEmpty else { return }
    let items = saved.map { s -> NSPasteboardItem in
        let item = NSPasteboardItem()
        for (t, d) in s.entries { item.setData(d, forType: t) }
        return item
    }
    pb.writeObjects(items)
}

func putTextOnPasteboard(_ text: String) {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(text, forType: .string)
}

func axElementValue(_ el: AXUIElement) -> String? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, kAXValueAttribute as CFString, &v) == .success, let v else { return nil }
    if let s = v as? String { return s }
    if let a = v as? NSAttributedString { return a.string }
    return nil
}

func axSetElementValue(_ el: AXUIElement, _ value: String) -> Bool {
    var settable: DarwinBoolean = false
    guard AXUIElementIsAttributeSettable(el, kAXValueAttribute as CFString, &settable) == .success, settable.boolValue else { return false }
    return AXUIElementSetAttributeValue(el, kAXValueAttribute as CFString, value as CFString) == .success
}

func axIsFocused(_ el: AXUIElement) -> Bool {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, kAXFocusedAttribute as CFString, &v) == .success, let b = v as? Bool else { return false }
    return b
}

func postCommandKey(_ key: CGKeyCode) -> Bool {
    let source = CGEventSource(stateID: .hidSystemState)
    guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
          let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else { return false }
    down.flags = .maskCommand
    up.flags = .maskCommand
    down.post(tap: .cghidEventTap)
    up.post(tap: .cghidEventTap)
    return true
}

let KEY_A: CGKeyCode = 0
let KEY_X: CGKeyCode = 7
let KEY_V: CGKeyCode = 9

func sameBarText(_ a: String, _ b: String) -> Bool {
    a.trimmingCharacters(in: .whitespacesAndNewlines) == b.trimmingCharacters(in: .whitespacesAndNewlines)
}

func shortText(_ s: String) -> String {
    let t = s.replacingOccurrences(of: "\n", with: " ")
    return t.count > 40 ? String(t.prefix(40)) + "..." : t
}

final class TypedTextStart {
    static let shared = TypedTextStart()

    var active = false
    var savedText = ""
    var savedClipboard: [SavedPasteboardItem] = []
    var clipboardOwned = false
    var pasteboardChangeCount = -1
    var clipboardSettled = false
    var draftLeftOnClipboard = false
    var cleared = false
    var completion: ((Bool) -> Void)?

    // Finds the Prompt bar fresh each time, since Grok can rebuild it when a call starts.
    func currentBar() -> (AXUIElement, String)? {
        let snap = readGrokSnapshot()
        guard let el = snap.messageBar else { return nil }
        return (el, axElementValue(el) ?? snap.messageBarValue)
    }

    func begin(completion: @escaping (Bool) -> Void) {
        guard !active else { completion(false); return }
        let snap = readGrokSnapshot()
        guard let bar = snap.messageBar else {
            log("  typed text: message bar not found, doing nothing")
            completion(false)
            return
        }
        let raw = axElementValue(bar) ?? snap.messageBarValue
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            log("  typed text: message bar is empty now, doing nothing")
            completion(false)
            return
        }
        if DRY {
            log("  typed text (dry): would set aside \"\(shortText(raw))\", press Start voice chat, then put it back")
            completion(false)
            return
        }
        active = true
        cleared = false
        savedText = raw
        self.completion = completion
        savedClipboard = []
        clipboardOwned = false
        pasteboardChangeCount = -1
        clipboardSettled = false
        draftLeftOnClipboard = false
        log("  typed text: message bar has \"\(shortText(raw))\" and no Start voice chat")

        // Step 1: clear the bar with Accessibility. Keyboard cut only if that fails.
        if axSetElementValue(bar, "") {
            after(0.15) {
                let now = self.currentBar()?.1 ?? ""
                if now.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.cleared = true
                    log("  typed text: cleared the bar with Accessibility")
                    self.waitForStartButton(deadline: Date().addingTimeInterval(2.0))
                } else {
                    log("  typed text: Accessibility clear did not empty the bar, trying keyboard cut")
                    self.keyboardClear(bar)
                }
            }
        } else {
            log("  typed text: Accessibility cannot set the bar, trying keyboard cut")
            keyboardClear(bar)
        }
    }

    func after(_ s: Double, _ block: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: block)
    }

    // Focus the bar, confirm Grok is frontmost and the Prompt bar is focused.
    func focusBar(_ bar: AXUIElement) -> Bool {
        _ = AXUIElementSetAttributeValue(bar, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        return grokIsFrontmost() && axIsFocused(bar)
    }

    func barReadyForKeys() -> AXUIElement? {
        guard grokIsFrontmost(), let (el, _) = currentBar(), focusBar(el) else { return nil }
        guard grokIsFrontmost() && axIsFocused(el) else { return nil }
        return el
    }

    func postCommandKeyIfBarFocused(_ key: CGKeyCode) -> Bool {
        guard barReadyForKeys() != nil else {
            log("  typed text: Grok is not frontmost or the Prompt bar is not focused, not sending keys")
            return false
        }
        return postCommandKey(key)
    }

    func takeClipboardForFallback() {
        guard !clipboardOwned else { return }
        savedClipboard = savePasteboard()
        putTextOnPasteboard(savedText)
        pasteboardChangeCount = NSPasteboard.general.changeCount
        clipboardOwned = true
        clipboardSettled = false
        log("  typed text: Accessibility could not edit the bar; saved clipboard (\(savedClipboard.count) item(s)) and put the draft on the clipboard")
    }

    func keyboardClear(_ bar: AXUIElement) {
        takeClipboardForFallback()
        guard barReadyForKeys() != nil else {
            log("  typed text: could not focus the message bar, not sending keys")
            failBeforeStart(barCleared: false)
            return
        }
        guard postCommandKeyIfBarFocused(KEY_A) else {
            failBeforeStart(barCleared: false)
            return
        }
        after(0.08) {
            guard self.postCommandKeyIfBarFocused(KEY_X) else {
                self.failBeforeStart(barCleared: false)
                return
            }
            self.after(0.25) {
                let now = self.currentBar()?.1 ?? ""
                if now.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.cleared = true
                    // Cmd+X writes the draft back onto the clipboard. That write is still ours.
                    if self.clipboardOwned { self.pasteboardChangeCount = NSPasteboard.general.changeCount }
                    log("  typed text: cleared the bar with Cmd+A, Cmd+X")
                    self.waitForStartButton(deadline: Date().addingTimeInterval(2.0))
                } else {
                    log("  typed text: keyboard cut did not empty the bar")
                    self.failBeforeStart(barCleared: false)
                }
            }
        }
    }

    func waitForStartButton(deadline: Date) {
        after(0.1) {
            let snap = readGrokSnapshot()
            if snap.callUp {
                log("  typed text: a call is already up")
                self.restoreText { _ in self.finish(true) }
                return
            }
            if let start = snap.startVoice, grokIsFrontmost() {
                log("  typed text: Start voice chat appeared (\(start.role))")
                self.pressStart(start)
                return
            }
            if Date() < deadline {
                self.waitForStartButton(deadline: deadline)
                return
            }
            log("  typed text: Start voice chat did not appear within 2 s")
            self.failBeforeStart(barCleared: true)
        }
    }

    func pressStart(_ start: AXControl) {
        log("  press context: frontmost \(frontmostID()), focused window \"\(focusedWindowLabel())\"")
        if start.hasClickableFrame {
            _ = clickAXElementCenter(start.el)
        } else {
            _ = press(start.el)
        }
        let pressedAt = Date()
        waitForCall(pressedAt: pressedAt, deadline: pressedAt.addingTimeInterval(4.0), axFallbackUsed: false)
    }

    func waitForCall(pressedAt: Date, deadline: Date, axFallbackUsed: Bool) {
        after(0.1) {
            let snap = readGrokSnapshot()
            if snap.callUp {
                log("  typed text: call is live")
                self.restoreText { ok in
                    if !ok { log("  typed text: call started, but the text could not be put back in the bar") }
                    self.finish(true)
                }
                return
            }
            var used = axFallbackUsed
            if !used && Date().timeIntervalSince(pressedAt) >= 2.0 {
                used = true
                if let start = snap.startVoice {
                    log("  typed text: click did not start the call, AXPress fallback")
                    _ = press(start.el)
                }
            }
            if Date() < deadline {
                self.waitForCall(pressedAt: pressedAt, deadline: deadline, axFallbackUsed: used)
                return
            }
            log("  typed text: call did not start")
            self.failBeforeStart(barCleared: true)
        }
    }

    // Put the saved text back: AX set first, then focus + Cmd+V only if AX set fails. Verify by reading the bar.
    func restoreText(_ done: @escaping (Bool) -> Void) {
        guard let (bar, now) = currentBar() else {
            log("  typed text: message bar not found for restore")
            leaveDraftOnClipboard()
            done(false)
            return
        }
        if sameBarText(now, savedText) {
            log("  typed text: bar already has the saved text")
            done(true)
            return
        }
        if !now.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Something else is in the bar now. Don't overwrite it.
            log("  typed text: bar has other text now (\"\(shortText(now))\"), not overwriting")
            leaveDraftOnClipboard()
            done(false)
            return
        }
        if axSetElementValue(bar, savedText) {
            after(0.2) {
                let v = self.currentBar()?.1 ?? ""
                if sameBarText(v, self.savedText) {
                    log("  typed text: put back in the bar with Accessibility, verified")
                    done(true)
                } else {
                    log("  typed text: Accessibility restore did not stick, trying Cmd+V")
                    self.pasteBack(done)
                }
            }
        } else {
            log("  typed text: Accessibility cannot set the bar, trying Cmd+V")
            pasteBack(done)
        }
    }

    func pasteBack(_ done: @escaping (Bool) -> Void) {
        takeClipboardForFallback()
        if NSPasteboard.general.changeCount != pasteboardChangeCount {
            log("  typed text: clipboard changed before paste, not pasting")
            done(false)
            return
        }
        if NSPasteboard.general.string(forType: .string) != savedText {
            putTextOnPasteboard(savedText)
            pasteboardChangeCount = NSPasteboard.general.changeCount
        }
        guard postCommandKeyIfBarFocused(KEY_V) else {
            log("  typed text: could not focus the message bar for paste")
            leaveDraftOnClipboard()
            done(false)
            return
        }
        after(0.3) {
            let v = self.currentBar()?.1 ?? ""
            if sameBarText(v, self.savedText) {
                log("  typed text: pasted back in the bar, verified")
                done(true)
            } else {
                log("  typed text: paste did not restore the bar (now \"\(shortText(v))\")")
                self.leaveDraftOnClipboard()
                done(false)
            }
        }
    }

    func leaveDraftOnClipboard() {
        if NSPasteboard.general.string(forType: .string) != savedText { putTextOnPasteboard(savedText) }
        pasteboardChangeCount = NSPasteboard.general.changeCount
        draftLeftOnClipboard = true
        clipboardSettled = true
        log("  typed text: draft could not go back in the bar, so it was left on the clipboard")
    }

    // Always-run clipboard restore. Skip if the user copied something new, or if the draft had to stay on the clipboard.
    func settleClipboard() {
        guard clipboardOwned, !clipboardSettled else { return }
        clipboardSettled = true
        if draftLeftOnClipboard { return }
        if NSPasteboard.general.changeCount != pasteboardChangeCount {
            log("  typed text: clipboard changed after Hey Grok wrote it, leaving the new clipboard alone")
            return
        }
        restorePasteboard(savedClipboard)
        log("  typed text: original clipboard restored")
    }

    func restoreClipboardOnQuit() {
        guard active else { return }
        if cleared, let (bar, now) = currentBar(), now.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            _ = axSetElementValue(bar, savedText)
        }
        if cleared && !draftLeftOnClipboard {
            let now = currentBar()?.1 ?? ""
            if !sameBarText(now, savedText) { leaveDraftOnClipboard() }
        }
        settleClipboard()
        active = false
    }

    func failBeforeStart(barCleared: Bool) {
        if !barCleared && !cleared {
            finish(false)
            return
        }
        restoreText { _ in self.finish(false) }
    }

    func finish(_ started: Bool) {
        settleClipboard()
        active = false
        let c = completion
        completion = nil
        savedClipboard = []
        clipboardOwned = false
        c?(started)
    }
}
