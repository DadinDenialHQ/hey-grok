// Hey Grok: standalone replacement for the Hammerspoon F4 -> Grok voice rule and the F5 mic mute rule.
// The Call key defaults to F4 (Spotlight) and the Mute key defaults to F5 (Dictation). Settings can assign other keys.
// Hey Grok catches those keys itself with an event tap; no Karabiner needed.
// It still listens for F18 and Cmd+Shift+0 as a fallback (what Karabiner used to send).
//   Call key (F18): from any app. Each tap, right away: bring Grok Bot to the front (launch it if needed, unhide, unminimize),
//             then press "Hang up" (red logo, VOICE OFF) or start voice (green logo, VOICE ON).
//             Start voice still works when the message bar already has typed text; that text is left alone.
//             A second press within 0.5 s of the last accepted press is ignored and logged.
//             Grok is never minimized or hidden, unless "Minimize Grok after hanging up" is on and the press was Hang up.
//   Mute key (Cmd+Shift+0): during a call, click Mute/Unmute. The Dictation key is always swallowed, including when no call is running, so it does not open Siri. Hold (0.6 s or more) while muted, with push-to-talk on, talks while held and mutes on release. A tap while live mutes and stays muted.
//   Wake word: with the setting on, "hey Grok" starts a voice chat when none is running (same path as the Call key), and unmutes a muted call.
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
import ApplicationServices

let args = CommandLine.arguments
let DRY = args.contains("--dry")
let PROBE = args.contains("--probe")
let SNAPSHOT: String? = args.firstIndex(of: "--snapshot").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
let MICSTATE = args.contains("--micstate")   // read-only: print Grok's mic state and exit
let SNAPSHOT_PREFS: String? = args.firstIndex(of: "--snapshot-prefs").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }

if let dir = SNAPSHOT {
    MainActor.assumeIsolated {
        let ok = renderSnapshots(dir)
        print("snapshots written: \(ok)")
        exit(ok ? 0 : 1)
    }
}

if args.contains("--f4test") {   // run the Call key path once (add --dry to press nothing), then exit
    DispatchQueue.main.asyncAfter(deadline: .now() + 16.5) { exit(0) }
    DispatchQueue.main.async { onGrokKey() }
    RunLoop.main.run()
}

if MICSTATE {
    let snap = readGrokSnapshot()
    print("frontmost: \(frontmostID())  grokFrontmost=\(grokIsFrontmost())")
    print("grok mic: " + describeMic(snap.micRead))
    print("voice button: \(snap.voiceAction?.label ?? "none")")
    print("typed text in message bar: \(snap.messageBarHasText)")
    snap.logSummary(prefix: "micstate")
    exit(0)
}

if PROBE {
    print("probe: accessibility=\(AXIsProcessTrusted())")
    let snap = readGrokSnapshot()
    if let hit = snap.voiceAction { print("probe voice target: \(hit.label)") }
    else { print("probe voice target: none found" + (grokBotApp() == nil ? " (Grok Bot not running)" : "")) }
    snap.logSummary(prefix: "probe")
    print("probe message bar found: \(snap.messageBar != nil)  send button: \(snap.sendButton?.primaryLabel ?? "none")")
    if snap.voiceAction == nil && snap.messageBarHasText && !snap.callUp {
        print("probe: bar has text and no Start voice chat; Call key would set the text aside, start voice, and put it back")
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
