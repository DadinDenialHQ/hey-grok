import AppKit
import ApplicationServices

enum VoiceSessionPhase {
    case idle
    case bringingForward
    case pressing
    case confirming
}

enum VoiceIntent {
    case toggle
    case start
    case hangUp
}

// Owns start/hang-up. Call key, wake word, and auto-close request work through this object.
final class VoiceSession {
    static let shared = VoiceSession()

    var phase: VoiceSessionPhase = .idle
    var intent: VoiceIntent = .toggle
    var reason = "Call key"
    var forcesPress = false
    var wasFront = true
    var coldLaunch = false
    var pressTime = Date.distantPast
    var axFallbackUsed = false
    var startedAt = Date()
    var foundLogged = false
    var lastTap = Date.distantPast
    var turningOn = false
    // While this is in the future and no call is up, the wake listener stays off so it does not
    // take the microphone while Grok Bot is opening its own.
    var wakeHoldUntil = Date.distantPast

    var inProgress: Bool { phase != .idle }

    func msSinceStart() -> String { String(format: "%.0f ms", Date().timeIntervalSince(startedAt) * 1000) }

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

    func requestToggle(reason: String) {
        request(intent: .toggle, reason: reason, forcesPress: false)
    }

    func requestStart(reason: String) {
        request(intent: .start, reason: reason, forcesPress: true)
    }

    func requestHangUp(reason: String) {
        request(intent: .hangUp, reason: reason, forcesPress: true)
    }

    private func request(intent: VoiceIntent, reason: String, forcesPress: Bool) {
        if inProgress {
            log("\(reason) ignored (previous voice action still in progress)")
            return
        }
        self.intent = intent
        self.reason = reason
        self.forcesPress = forcesPress
        axFallbackUsed = false
        let running = grokBotApp() != nil
        coldLaunch = !running
        wasFront = running && grokIsFrontmost()
        startedAt = Date()
        foundLogged = false
        grokReopenAttempted = false
        lastTap = Date()
        phase = .bringingForward
        log(reason + (running ? "" : " (Grok Bot not running, launching)") + (wasFront ? "" : " (Grok was not in front)") + (DRY ? " (dry)" : ""))
        _ = bringGrokForward()
        waitForVoiceButton(deadline: Date().addingTimeInterval(running ? 8.0 : 20.0), firstDelay: 0)
    }

    // Wait until Grok shows Hang up, Start voice chat, or an alternate start control
    // (including a voice/mic button beside Send when the message bar already has text).
    func waitForVoiceButton(deadline: Date, firstDelay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + firstDelay) {
            let snap = readGrokSnapshot()
            if snap.voiceAction == nil && grokBotApp() != nil && Date().timeIntervalSince(lastGrokReveal) > 0.45 {
                revealGrokUI(reason: "still no voice button")
            }
            let hit = snap.voiceAction
            // Text in the bar: Grok shows Send message instead of Start voice chat. Set the text aside, start voice, put it back.
            if hit == nil, self.intent != .hangUp, snap.running, snap.messageBarHasText, snap.messageBar != nil,
               !TypedTextStart.shared.active, grokIsFrontmost() || DRY {
                self.phase = .pressing
                snap.logSummary(prefix: "  snapshot")
                TypedTextStart.shared.begin { started in
                    self.finishVoice(turningOn: true, on: started, confirmed: started)
                }
                return
            }
            // A hidden Start voice chat control can report disabled. Still use it when the composer has text.
            let enabledOK = hit.map { buttonEnabled($0.el) || snap.messageBarHasText } ?? false
            let ready = hit != nil && (DRY || (grokIsFrontmost() && enabledOK))
            guard ready, let hit else {
                if Date() < deadline { self.waitForVoiceButton(deadline: deadline, firstDelay: 0.05); return }
                guard let hit else {
                    snap.logSummary(prefix: "  snapshot")
                    self.phase = .idle
                    log("  target: none found, doing nothing" + (grokBotApp() == nil ? " (Grok Bot not running)" : " (Grok is running but its voice button never appeared)") + (DRY ? " (dry)" : ""))
                    return
                }
                log("  Grok not frontmost or button not enabled yet, pressing anyway")
                snap.logSummary(prefix: "  snapshot")
                self.settleThenPress(hit)
                return
            }
            if !self.foundLogged {
                self.foundLogged = true
                snap.logSummary(prefix: "  snapshot")
                log("  button found: \(hit.label) at " + self.msSinceStart() + " after start")
            }
            self.settleThenPress(hit)
        }
    }

    func settleThenPress(_ hit: ButtonHit) {
        phase = .pressing
        let settle = wasFront ? 0.0 : 0.2
        DispatchQueue.main.asyncAfter(deadline: .now() + settle) {
            let snap = readGrokSnapshot()
            let h = snap.voiceAction ?? hit
            if self.coldLaunch && snap.hangUp != nil {
                log("  cold launch shows Hang up already, not pressing")
                overlay.showGrok(on: true)
                self.phase = .idle
                return
            }
            if self.intent == .start && snap.callUp {
                log("  start requested but a call is already up, not pressing")
                overlay.showGrok(on: true)
                self.phase = .idle
                LiveBadge.shared.refreshSoon()
                return
            }
            if self.intent == .hangUp && !snap.callUp {
                log("  hang up requested but no call is up, not pressing")
                self.phase = .idle
                return
            }
            if !self.forcesPress && !self.wasFront && !Settings.shared.startVoiceWhenCallKeyOpens {
                log("  Grok brought forward; \"Start voice when the Call key opens Grok\" is off, not pressing")
                self.phase = .idle
                LiveBadge.shared.refreshSoon()
                return
            }
            let turningOn = snap.hangUp == nil && !snap.callUp
            self.turningOn = turningOn
            log("  target: \(h.label) -> \(turningOn ? "VOICE ON" : "VOICE OFF")" + (DRY ? " (dry)" : ""))
            log("  press context: frontmost \(frontmostID()), focused window \"\(focusedWindowLabel())\"")
            if turningOn {
                // Electron ignores AXPress on this button. Click its center, then give the window a moment.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    let current = readGrokSnapshot()
                    self.pressTime = Date()
                    if current.hangUp == nil, let start = current.startVoice, grokIsFrontmost() {
                        // A hidden Start voice chat control often has no clickable frame. Press it instead of giving up.
                        if start.hasClickableFrame {
                            _ = clickAXElementCenter(start.el)
                        } else {
                            log("  start control has no clickable frame (hidden=\(start.hidden)); AXPress")
                            _ = press(start.el)
                        }
                    } else if current.hangUp == nil, current.startVoice != nil {
                        log("  mouse click skipped: Grok is not frontmost (\(frontmostID()))")
                    } else {
                        current.logSummary(prefix: "  snapshot")
                        log("  mouse click skipped: button is \(current.voiceAction?.label ?? "none")")
                    }
                    if DRY {
                        overlay.showGrok(on: true)
                        self.phase = .idle
                        return
                    }
                    self.phase = .confirming
                    self.verifyVoice(turningOn: true, deadline: Date().addingTimeInterval(4.0))
                }
                return
            }
            self.pressTime = Date()
            if grokBotApp()?.isHidden == true { revealGrokUI(reason: "hang up") }
            let hangEl = snap.hangUp?.el ?? h.el
            let clicked = clickAXElementCenter(hangEl)
            log("  hang up click at " + self.msSinceStart() + " after start" + (clicked ? "" : " (no click)"))
            if DRY {
                overlay.showGrok(on: false)
                self.phase = .idle
                return
            }
            self.phase = .confirming
            self.verifyVoice(turningOn: false, deadline: Date().addingTimeInterval(3.0))
        }
    }

    func finishVoice(turningOn: Bool, on: Bool, confirmed: Bool) {
        let snap = readGrokSnapshot()
        log("  confirmed at " + msSinceStart() + " after start")
        log("  result: \(snap.voiceAction?.label ?? "no voice button") -> \(on ? "VOICE ON" : "VOICE OFF")" + (confirmed ? "" : " (not confirmed)"))
        overlay.showGrok(on: on)
        phase = .idle
        LiveBadge.shared.refreshSoon()
        if !on && !turningOn && Settings.shared.minimizeAfterHangUp {
            DispatchQueue.main.asyncAfter(deadline: .now() + MINIMIZE_DELAY) { minimizeGrokWindows() }
        }
    }

    // After pressing, poll for the real call state. Turning on: Hang up, or the in-call mic button.
    // Hanging up: the call is no longer up. The unused allowRetry branch is gone; a second Start press is never sent.
    func verifyVoice(turningOn: Bool, deadline: Date) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            let snap = readGrokSnapshot()
            if turningOn && snap.callUp {
                self.finishVoice(turningOn: true, on: true, confirmed: true)
                return
            }
            if turningOn && !self.axFallbackUsed && Date().timeIntervalSince(self.pressTime) >= 2.0 {
                self.axFallbackUsed = true
                if let start = snap.startVoice, snap.hangUp == nil, snap.mute == nil {
                    log("  click did not flip the button, AXPress fallback")
                    log("  press context: frontmost \(frontmostID()), focused window \"\(focusedWindowLabel())\"")
                    let ok = press(start.el)
                    log("  AXPress \"\(start.primaryLabel)\"" + (ok ? "" : " failed"))
                }
            }
            if !turningOn && !self.axFallbackUsed && Date().timeIntervalSince(self.pressTime) >= 1.0 {
                self.axFallbackUsed = true
                if let hang = snap.hangUp {
                    log("  hang up title did not flip, AXPress fallback")
                    let ok = press(hang.el)
                    log("  AXPress \"Hang up\"" + (ok ? "" : " failed"))
                }
            }
            if !turningOn && !snap.callUp {
                self.finishVoice(turningOn: false, on: false, confirmed: true)
                return
            }
            if Date() < deadline {
                self.verifyVoice(turningOn: turningOn, deadline: deadline)
                return
            }
            if turningOn {
                log("  voice still starting or the button has not flipped; not pressing Start voice chat again")
                let on = snap.callUp
                self.finishVoice(turningOn: true, on: on, confirmed: on)
            } else {
                let off = !snap.callUp
                self.finishVoice(turningOn: false, on: !off, confirmed: off)
            }
        }
    }
}

func onGrokKey() {
    if HotkeyCapture.shared.isRecording { return }
    guard Settings.shared.callKeyEnabled else { return }
    if VoiceSession.shared.inProgress { log("Call key ignored (previous Call key still in progress)"); return }
    let now = Date()
    if now.timeIntervalSince(VoiceSession.shared.lastTap) < REPEAT_WINDOW {
        log("repeat press ignored")
        return
    }
    VoiceSession.shared.lastTap = now
    AudioChatIdle.shared.noteInteraction("Call key")
    VoiceSession.shared.requestToggle(reason: "Call key pressed")
}

func holdWakeMicForVoiceStart() { VoiceSession.shared.holdWakeMicForVoiceStart() }
func wakeMicHeldForVoiceStart() -> Bool { VoiceSession.shared.wakeMicHeldForVoiceStart() }
