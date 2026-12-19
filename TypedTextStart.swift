import AppKit
import ApplicationServices

// Starting voice while the message bar has typed text.
// Grok swaps "Start voice chat" for "Send message" once the bar has text, so the typed text is set aside,
// "Start voice chat" is pressed, and the text goes back into the bar once the call is live.
// The text is never sent: Send and Return are never pressed.

struct SavedPasteboardItem {
    var entries: [(NSPasteboard.PasteboardType, Data)]
}

func savePasteboard() -> [SavedPasteboardItem] {
    let pb = NSPasteboard.general
    return (pb.pasteboardItems ?? []).map { item in
        SavedPasteboardItem(entries: item.types.compactMap { t in item.data(forType: t).map { (t, $0) } })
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
        savedClipboard = savePasteboard()
        log("  typed text: message bar has \"\(shortText(raw))\" and no Start voice chat; saved clipboard (\(savedClipboard.count) item(s))")
        putTextOnPasteboard(raw)
        log("  typed text: safety copy of the text put on the clipboard")

        // Step 1: clear the bar. AX set first, keyboard cut only if that fails.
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

    // Focus the bar, confirm it has focus, then Cmd+A and Cmd+X.
    func focusBar(_ bar: AXUIElement) -> Bool {
        _ = AXUIElementSetAttributeValue(bar, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        return grokIsFrontmost() && axIsFocused(bar)
    }

    func keyboardClear(_ bar: AXUIElement) {
        guard let (el, _) = currentBar() ?? Optional((bar, "")), focusBar(el) else {
            log("  typed text: could not focus the message bar, not sending keys")
            failBeforeStart(barCleared: false)
            return
        }
        _ = postCommandKey(KEY_A)
        after(0.08) {
            _ = postCommandKey(KEY_X)
            self.after(0.25) {
                let now = self.currentBar()?.1 ?? ""
                if now.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.cleared = true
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

    // Put the saved text back: AX set first, then focus + Cmd+V. Verify by reading the bar.
    func restoreText(_ done: @escaping (Bool) -> Void) {
        guard let (bar, now) = currentBar() else {
            log("  typed text: message bar not found for restore")
            leaveOnClipboard()
            done(false)
            return
        }
        if sameBarText(now, savedText) {
            log("  typed text: bar already has the saved text")
            clipboardBack()
            done(true)
            return
        }
        if !now.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Something else is in the bar now (Drey typed). Don't overwrite it.
            log("  typed text: bar has other text now (\"\(shortText(now))\"), not overwriting")
            leaveOnClipboard()
            done(false)
            return
        }
        if axSetElementValue(bar, savedText) {
            after(0.2) {
                let v = self.currentBar()?.1 ?? ""
                if sameBarText(v, self.savedText) {
                    log("  typed text: put back in the bar with Accessibility, verified")
                    self.clipboardBack()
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
        // Make sure the clipboard holds the saved text before pasting.
        if NSPasteboard.general.string(forType: .string) != savedText { putTextOnPasteboard(savedText) }
        guard let (bar, _) = currentBar(), focusBar(bar) else {
            log("  typed text: could not focus the message bar for paste")
            leaveOnClipboard()
            done(false)
            return
        }
        _ = postCommandKey(KEY_V)
        after(0.3) {
            let v = self.currentBar()?.1 ?? ""
            if sameBarText(v, self.savedText) {
                log("  typed text: pasted back in the bar, verified")
                self.clipboardBack()
                done(true)
            } else {
                log("  typed text: paste did not restore the bar (now \"\(shortText(v))\")")
                self.leaveOnClipboard()
                done(false)
            }
        }
    }

    func clipboardBack() {
        restorePasteboard(savedClipboard)
        log("  typed text: original clipboard restored")
    }

    func leaveOnClipboard() {
        if NSPasteboard.general.string(forType: .string) != savedText { putTextOnPasteboard(savedText) }
        log("  typed text left on clipboard")
    }

    func failBeforeStart(barCleared: Bool) {
        if !barCleared && !cleared {
            // The bar was never emptied. Just put the clipboard back.
            clipboardBack()
            finish(false)
            return
        }
        restoreText { _ in self.finish(false) }
    }

    func finish(_ started: Bool) {
        active = false
        let c = completion
        completion = nil
        c?(started)
    }
}
