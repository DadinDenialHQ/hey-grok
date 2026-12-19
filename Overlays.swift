import AppKit

let GREEN = NSColor(srgbRed: 0.13, green: 0.77, blue: 0.37, alpha: 1)
let RED = NSColor(srgbRed: 0.90, green: 0.20, blue: 0.20, alpha: 1)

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
        // One Accessibility snapshot; read-only.
        apply(readGrokSnapshot().callState)
        KeyTapStateStore.shared.refreshFromMain()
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
