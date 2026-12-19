import AppKit
import ApplicationServices

// MARK: - Mute key (tap = toggle mute, hold = push-to-talk)

final class MicKey {
    static let shared = MicKey()
    var pressTime = Date()
    var wasMuted = false
    var active = false          // this press was accepted (call active, state read)
    var holdWork: DispatchWorkItem?
    var down = false
    var talking = false         // push-to-talk unmuted this hold
    var busyUntil = Date.distantPast
    var ignoreUntil = Date.distantPast   // swallow a second mute-key event from the same physical key

    // Click the mic checkbox. AXPress does nothing on Grok's bottom voice bar, so it is only the fallback.
    func clickMic(wantMuted: Bool, why: String, pushToTalk: Bool = false) {
        let hidden = grokBotApp()?.isHidden == true
        if hidden { revealGrokUI(reason: "mic") }
        let fire = {
            let snap = readGrokSnapshot()
            guard let hit = snap.mute else { log("  \(why): mute button gone"); return }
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
        guard Settings.shared.muteKeyEnabled else { return }
        if down { return }   // key repeat, or the dictation key and F5 both arriving for one press
        if Date() < ignoreUntil { log("Mute key ignored (duplicate key)"); return }
        if Date() < busyUntil { log("Mute key pressed too soon after last change, ignored"); return }
        let snap = readGrokSnapshot()
        guard let (state, _) = snap.micRead else {
            log("Mute key pressed: " + describeMic(nil) + ", doing nothing")
            return
        }
        down = true
        active = true
        talking = false
        ignoreUntil = Date().addingTimeInterval(0.45)
        AudioChatIdle.shared.noteInteraction("Mute key")
        pressTime = Date()
        wasMuted = state == .muted
        log("Mute key pressed (front app \(frontmostID())): Grok mic is " + describeMic(snap.micRead))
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
        let snap = readGrokSnapshot()
        guard let (st, _) = snap.micRead else { log("menu-bar click: " + describeMic(nil) + ", nothing pressed"); return }
        log("menu-bar click (front app \(frontmostID())): Grok mic is " + describeMic(snap.micRead))
        AudioChatIdle.shared.noteInteraction("menu bar")
        busyUntil = Date().addingTimeInterval(0.4)
        clickMic(wantMuted: st != .muted, why: "menu bar")
    }

    func onRelease() {
        guard down else { return }
        down = false
        holdWork?.cancel(); holdWork = nil
        // A second mute-key event (dictation key plus F5) arrives just after the first and would undo the toggle.
        ignoreUntil = Date().addingTimeInterval(0.35)
        guard active else { return }
        active = false
        AudioChatIdle.shared.noteInteraction("Mute key release")
        guard Settings.shared.muteKeyEnabled else { return }
        let held = Date().timeIntervalSince(pressTime)
        if talking {
            log(String(format: "Mute key released (push-to-talk, held %.0f ms)", held * 1000))
            clickMic(wantMuted: true, why: "push-to-talk release", pushToTalk: true)
            return
        }
        if wasMuted {
            log(String(format: "Mute key tap: unmute (held %.0f ms)", held * 1000))
            clickMic(wantMuted: false, why: "unmute")
            return
        }
        // Mute was already clicked on key down. Do not click again on release.
        log(String(format: "Mute key released (held %.0f ms), mute already clicked", held * 1000))
    }
}
