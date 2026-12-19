import AppKit
import SwiftUI
import ApplicationServices

let overlay = Overlay()

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem?
    var statusMenu: NSMenu?

    func applicationDidFinishLaunching(_ note: Notification) {
        let trusted = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        Settings.shared.accessibilityOK = trusted
        log("Grok Voice started" + (DRY ? " (dry mode)" : "") + "; accessibility=" + (trusted ? "granted" : "NOT granted"))
        wakeWordSelfCheck()
        WakeWord.shared.applySensitivity(Settings.shared.wakeSensitivity)
        Settings.shared.logStartupVoiceSettings()
        Hotkeys.shared.installHandler()
        Hotkeys.shared.apply()
        LiveBadge.shared.start()
        Settings.shared.applyLoginDefault()
        WakeWord.shared.update()
        for k in ["showLiveBadge", "badgeMicColor", "badgeSize", "badgeRelX", "badgeRelY", "badgePosition"] { UserDefaults.standard.removeObject(forKey: k) }
        KeyTap.start()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in
            KeyTapStateStore.shared.refreshFromMain()
        }
        KeyTapStateStore.shared.refreshFromMain()

        // Menu-bar item: a slim text pill reading "Grok". Green while the mic is live, red while muted,
        // normal menu-bar text color when no call is active.
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        setMenuBarTitle(item.button, state: .none)
        let menu = NSMenu()
        menu.delegate = self
        statusMenu = menu
        item.button?.target = self
        item.button?.action = #selector(statusClicked(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
        LiveBadge.shared.statusButton = item.button
        LiveBadge.shared.menuNeedsRefresh = true
        LiveBadge.shared.refreshSoon()
        rebuildMenu(menu)

        if !Settings.shared.tourDone {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { WindowManager.shared.showTour() }
        }
    }

    // Plain click during a call toggles live/muted. Right-click, Control-click or Option-click,
    // or any click with no call, opens the menu.
    @objc func statusClicked(_ sender: Any?) {
        let ev = NSApp.currentEvent
        let mods = ev?.modifierFlags.intersection([.control, .option, .command, .shift]) ?? []
        let right = ev?.type == .rightMouseUp
        LiveBadge.shared.poll()
        if !right && mods.isEmpty && LiveBadge.shared.state != .none {
            MicKey.shared.clickToggle()
            return
        }
        guard let item = statusItem, let menu = statusMenu else { return }
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    func menuWillOpen(_ menu: NSMenu) {
        Settings.shared.refreshStatus()
        rebuildMenu(menu)
    }

    func rebuildMenu(_ menu: NSMenu) {
        let s = Settings.shared
        menu.removeAllItems()
        let head = NSMenuItem(title: "Hey Grok", action: nil, keyEquivalent: "")
        head.image = bundledImage("AppIconSource").map { i -> NSImage in
            let c = NSImage(size: NSSize(width: 16, height: 16)); c.lockFocus()
            i.draw(in: NSRect(x: 0, y: 0, width: 16, height: 16)); c.unlockFocus(); return c
        }
        menu.addItem(head)
        func state(_ title: String, on: Bool, symbol: String) {
            let it = NSMenuItem(title: title + (on ? "  ·  On" : "  ·  Off"), action: nil, keyEquivalent: "")
            let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            img?.isTemplate = true
            it.image = img
            menu.addItem(it)
        }
        state("Call key \(s.callKey.displayName)", on: s.callKeyEnabled, symbol: "waveform")
        state("Mute key \(s.muteKey.displayName)", on: s.muteKeyEnabled, symbol: s.muteKeyEnabled ? "mic" : "mic.slash")
        if !s.accessibilityOK {
            let warn = NSMenuItem(title: "Accessibility not granted", action: #selector(openAccessibility), keyEquivalent: "")
            warn.target = self
            warn.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            menu.addItem(warn)
        }
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        settings.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        menu.addItem(settings)
        let tour = NSMenuItem(title: "Show Tour", action: #selector(openTour), keyEquivalent: "")
        tour.target = self
        tour.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        menu.addItem(tour)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Hey Grok", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc func openSettings() { WindowManager.shared.showSettings() }
    @objc func openTour() { WindowManager.shared.showTour() }
    @objc func openAccessibility() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        TypedTextStart.shared.restoreClipboardOnQuit()
    }
}

// MARK: - Snapshots

@MainActor
func renderPNG<V: View>(_ view: V, to path: String) -> Bool {
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    guard let img = renderer.nsImage, let tiff = img.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff), let data = rep.representation(using: .png, properties: [:]) else { return false }
    return (try? data.write(to: URL(fileURLWithPath: path))) != nil
}

@MainActor
func renderSnapshots(_ dir: String) -> Bool {
    var ok = true
    let o = Overlay()
    ok = o.snapshotGrok(on: true, to: dir + "/overlay-on.png") && ok
    ok = o.snapshotGrok(on: false, to: dir + "/overlay-off.png") && ok
    ok = o.snapshotMic(muted: false, sublabel: nil, to: dir + "/overlay-mic-live.png") && ok
    ok = o.snapshotMic(muted: true, sublabel: nil, to: dir + "/overlay-mic-muted.png") && ok
    ok = o.snapshotMic(muted: false, sublabel: "PUSH TO TALK", to: dir + "/overlay-mic-ptt.png") && ok
    ok = o.snapshotMic(muted: true, sublabel: nil, to: dir + "/overlay-mic-ptt-release.png") && ok
    Settings.shared.refreshStatus()
    ok = renderPNG(SettingsView(snapshotLayout: true), to: dir + "/settings.png") && ok
    ok = renderPNG(SettingsView(previewWarning: true, snapshotLayout: true), to: dir + "/settings-f4f5-warning.png") && ok
    ok = renderPNG(F4F5WarningView(confirm: {}, cancel: {}), to: dir + "/f4f5-warning.png") && ok
    for i in 0..<tourPages.count {
        ok = renderPNG(TourView(page: i), to: dir + "/tour-\(i + 1).png") && ok
    }
    let del = AppDelegate()
    ok = renderMenuPNG(del, to: dir + "/menu.png") && ok
    let lb = LiveBadgeView()
    lb.muted = false
    if let d = lb.png(size: 30) { try? d.write(to: URL(fileURLWithPath: dir + "/grok-live-pill-live.png")) } else { ok = false }
    lb.muted = true
    if let d = lb.png(size: 30) { try? d.write(to: URL(fileURLWithPath: dir + "/grok-live-pill-muted.png")) } else { ok = false }
    return ok
}

extension Overlay {
    func snapshotGrok(on: Bool, to path: String) -> Bool {
        let view = BotLogoView(frame: NSRect(x: 0, y: 0, width: 340, height: 300))
        view.on = on
        guard let d = pngData(view) else { return false }
        return (try? d.write(to: URL(fileURLWithPath: path))) != nil
    }
    func snapshotMic(muted: Bool, sublabel: String?, to path: String) -> Bool {
        let view = MicOverlayView(frame: NSRect(x: 0, y: 0, width: 340, height: 300))
        view.muted = muted; view.sublabel = sublabel
        guard let d = pngData(view) else { return false }
        return (try? d.write(to: URL(fileURLWithPath: path))) != nil
    }
}

// Draws the status menu items into a PNG (menus can't be opened without showing UI).
@MainActor
func renderMenuPNG(_ del: AppDelegate, to path: String) -> Bool {
    let menu = NSMenu()
    del.rebuildMenu(menu)
    let titles = menu.items.map { $0.isSeparatorItem ? nil : $0.title }
    let font = NSFont.menuFont(ofSize: 13)
    let menuW: CGFloat = 260
    let menuH = titles.reduce(CGFloat(12)) { $0 + ($1 == nil ? 11 : 24) }
    let barH: CGFloat = 26
    let W = menuW + 32, H = barH + menuH + 24
    let img = NSImage(size: NSSize(width: W, height: H))
    img.lockFocus()
    NSColor(white: 0.16, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    NSColor(white: 0.10, alpha: 1).setFill(); NSRect(x: 0, y: H - barH, width: W, height: barH).fill()
    if let icon = bundledImage("AppIconSource") {
        icon.draw(in: NSRect(x: W - 16 - 18, y: H - barH + 4, width: 18, height: 18))
    }
    let mx: CGFloat = W - 16 - menuW, my: CGFloat = 12
    let panel = NSBezierPath(roundedRect: NSRect(x: mx, y: my, width: menuW, height: menuH), xRadius: 8, yRadius: 8)
    NSColor(white: 0.20, alpha: 1).setFill(); panel.fill()
    NSColor(white: 1, alpha: 0.12).setStroke(); panel.stroke()
    var y = my + menuH - 6
    for item in menu.items {
        if item.isSeparatorItem {
            y -= 11
            NSColor(white: 1, alpha: 0.15).setFill()
            NSRect(x: mx + 10, y: y + 5, width: menuW - 20, height: 1).fill()
            continue
        }
        y -= 24
        var tx = mx + 12
        if let ic = item.image {
            let tinted = ic.copy() as! NSImage
            tinted.draw(in: NSRect(x: tx, y: y + 4, width: 16, height: 16))
        }
        tx += 24
        let dim = item.action == nil && item.title != "Hey Grok"
        let str = NSAttributedString(string: item.title, attributes: [.font: item.title == "Hey Grok" ? NSFont.boldSystemFont(ofSize: 13) : font,
                                                                   .foregroundColor: dim ? NSColor(white: 0.72, alpha: 1) : NSColor.white])
        str.draw(at: NSPoint(x: tx, y: y + 4))
        if !item.keyEquivalent.isEmpty {
            let k = NSAttributedString(string: (item.keyEquivalentModifierMask.contains(.command) ? "⌘" : "") + item.keyEquivalent.uppercased(),
                                       attributes: [.font: font, .foregroundColor: NSColor(white: 0.6, alpha: 1)])
            k.draw(at: NSPoint(x: mx + menuW - 12 - k.size().width, y: y + 4))
        }
    }
    img.unlockFocus()
    guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
          let data = rep.representation(using: .png, properties: [:]) else { return false }
    return (try? data.write(to: URL(fileURLWithPath: path))) != nil
}
