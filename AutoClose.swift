import AppKit
import AVFoundation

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
        if VoiceSession.shared.inProgress {
            log("auto-close: voice action in progress, retrying")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                self.ending = false
                self.tick()
            }
            return
        }
        guard readGrokSnapshot().callUp else {
            log("auto-close: no active call, not ending")
            ending = false
            return
        }
        VoiceSession.shared.requestHangUp(reason: "auto-close: ending voice")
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
