import AppKit
import Speech
import AVFoundation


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
        let snap = readGrokSnapshot()
        snap.logSummary(prefix: "wake word snapshot")
        guard snap.callUp else {
            log("wake word: no call active, starting voice")
            // Do not call update() here. The state poll would see "no call" and open the mic again
            // before Grok Bot has started its own, and the call never comes up.
            holdWakeMicForVoiceStart()
            VoiceSession.shared.requestStart(reason: "wake word: starting voice")
            return
        }
        // Call is up. Unmute only when Grok's mic is muted. Never toggle a live mic off.
        guard let hit = snap.mute, hit.label == "Unmute" else {
            log("wake word: Grok mic is " + describeMic(snap.micRead) + ", doing nothing")
            update()
            return
        }
        log("  wake word unmute: clicking \"Unmute\"")
        MicKey.shared.clickMic(wantMuted: false, why: "wake word unmute")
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
