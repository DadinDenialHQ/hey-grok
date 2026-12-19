import AppKit
import SwiftUI

enum UI {
    static let bg = Color(red: 0.09, green: 0.09, blue: 0.10)
    static let card = Color.white.opacity(0.055)
    static let cardStroke = Color.white.opacity(0.08)
    static let secondary = Color.white.opacity(0.58)
    static let tertiary = Color.white.opacity(0.40)
    static let accent = Color(red: 0.36, green: 0.55, blue: 0.98)
    static let green = Color(red: 0.13, green: 0.77, blue: 0.37)
    static let red = Color(red: 0.90, green: 0.20, blue: 0.20)
    static let pad: CGFloat = 20
}

func bundledImage(_ name: String) -> NSImage? {
    guard let url = Bundle.main.url(forResource: name, withExtension: "png") else { return nil }
    return NSImage(contentsOf: url)
}

struct BundledImage: View {
    let name: String
    var body: some View {
        if let img = bundledImage(name) {
            Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
        } else {
            Color.clear
        }
    }
}

struct IconBadge: View {
    let symbol: String
    var tint: Color = UI.accent
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(tint.opacity(0.18))
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
        }
        .frame(width: 28, height: 28)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(UI.card))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UI.cardStroke, lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
    }
}


// macOS-style switch drawn in SwiftUI, so it looks the same on screen and in snapshots.
struct MacSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        ZStack(alignment: on ? .trailing : .leading) {
            Capsule().fill(on ? UI.accent : Color.white.opacity(0.18))
                .overlay(Capsule().stroke(Color.white.opacity(on ? 0.0 : 0.08), lineWidth: 1))
            Circle().fill(Color.white)
                .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
                .padding(2)
        }
        .frame(width: 38, height: 22)
        .contentShape(Capsule())
        .onTapGesture { withAnimation(.easeInOut(duration: 0.15)) { configuration.isOn.toggle() } }
        .accessibilityAddTraits(.isButton)
    }
}

struct SettingRow: View {
    let symbol: String
    var tint: Color = UI.accent
    let title: String
    let detail: String
    var status: String? = nil
    var statusColor: Color = UI.secondary
    var indented = false
    var disabled = false
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if indented { Spacer().frame(width: 28) }
            IconBadge(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    if let s = status {
                        Text(s).font(.system(size: 11, weight: .medium)).foregroundStyle(statusColor)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(statusColor.opacity(0.15)))
                    }
                }
                Text(detail).font(.system(size: 11.5)).foregroundStyle(UI.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            Toggle("", isOn: $isOn).toggleStyle(MacSwitchStyle()).labelsHidden()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .opacity(disabled ? 0.45 : 1)
        .disabled(disabled)
    }
}

struct RowDivider: View {
    var inset: CGFloat = 56
    var body: some View { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).padding(.leading, inset) }
}

struct CustomSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let frac = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
            let knob: CGFloat = 16
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.15)).frame(height: 4)
                Capsule().fill(UI.accent).frame(width: max(0, frac * (w - knob)) + knob / 2, height: 4)
                Circle().fill(Color.white).frame(width: knob, height: knob)
                    .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
                    .offset(x: frac * (w - knob))
            }
            .frame(height: g.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let f = min(1, max(0, (v.location.x - knob / 2) / max(1, w - knob)))
                let raw = range.lowerBound + Double(f) * (range.upperBound - range.lowerBound)
                value = min(range.upperBound, max(range.lowerBound, (raw / step).rounded() * step))
            })
        }
    }
}

struct SliderRow: View {
    let symbol: String
    let title: String
    let detail: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let text: String

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            IconBadge(symbol: symbol, tint: UI.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text(detail).font(.system(size: 11.5)).foregroundStyle(UI.secondary)
            }
            Spacer(minLength: 12)
            CustomSlider(value: $value, range: range, step: step).frame(width: 130, height: 20)
            Text(text).font(.system(size: 11.5, weight: .medium)).foregroundStyle(UI.secondary)
                .frame(width: 42, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// 0 is Never. The default is 15, registered in Settings and restored by Reset to defaults.
let AUTO_CLOSE_MINUTES: [Int] = [1, 5, 10, 15, 30, 45, 60, 0]

func autoCloseChoiceTitle(_ minutes: Int) -> String {
    if minutes == 0 { return "Never" }
    if minutes == 1 { return "1 minute" }
    return "\(minutes) minutes"
}

func autoCloseDurationPhrase(_ minutes: Int) -> String {
    if minutes == 0 { return "never" }
    if minutes == 1 { return "1 minute" }
    return "\(minutes) minutes"
}

struct AutoCloseChoices: View {
    @ObservedObject var s = Settings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Close after").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
            Text("1 minute, 5, 10, 15, 30, 45 or 60 minutes, or Never. Reset to defaults restores 15 minutes.")
                .font(.system(size: 11.5)).foregroundStyle(UI.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                choiceRow(Array(AUTO_CLOSE_MINUTES.prefix(3)))
                choiceRow(Array(AUTO_CLOSE_MINUTES.dropFirst(3).prefix(3)))
                choiceRow(Array(AUTO_CLOSE_MINUTES.suffix(2)))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .opacity(s.autoCloseEnabled ? 1 : 0.45)
        .disabled(!s.autoCloseEnabled)
    }

    private func choiceRow(_ minutes: [Int]) -> some View {
        HStack(spacing: 6) {
            ForEach(minutes, id: \.self) { minutes in choice(minutes) }
            Spacer(minLength: 0)
        }
    }

    private func choice(_ minutes: Int) -> some View {
        let on = s.autoCloseMinutes == minutes
        return Button(autoCloseChoiceTitle(minutes)) { s.autoCloseMinutes = minutes }
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: on ? .semibold : .medium))
            .foregroundStyle(Color.white.opacity(on ? 1 : 0.78))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(on ? UI.accent : Color.white.opacity(0.08)))
            .overlay(Capsule().stroke(Color.white.opacity(on ? 0 : 0.10), lineWidth: 1))
    }
}

struct WakeSensitivityChoices: View {
    @ObservedObject var s = Settings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Wake word sensitivity").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
            Text("Normal is the default. It boosts quiet speech so a normal voice can work from across a room, and it still ignores phrases like \"a rock\". High also accepts \"grok\" after any short word. Low is for close, clear speech.")
                .font(.system(size: 11.5)).foregroundStyle(UI.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                ForEach(WakeSensitivity.allCases, id: \.self) { level in
                    let on = s.wakeSensitivity == level
                    Button(level.title) { s.wakeSensitivity = level }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: on ? .semibold : .medium))
                        .foregroundStyle(Color.white.opacity(on ? 1 : 0.78))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(on ? UI.accent : Color.white.opacity(0.08)))
                        .overlay(Capsule().stroke(Color.white.opacity(on ? 0 : 0.10), lineWidth: 1))
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(0.6)
            .foregroundStyle(UI.tertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4)
    }
}

// MARK: - Settings window

struct HotkeyAssignRow: View {
    let symbol: String
    let title: String
    let detail: String
    let slot: String
    let keyName: String
    @Binding var isOn: Bool
    @ObservedObject var s = Settings.shared

    var recording: Bool { s.recordingSlot == slot }

    var assigned: AssignedHotkey { slot == "call" ? s.callKey : s.muteKey }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                IconBadge(symbol: symbol, tint: UI.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(UI.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                Button(recording ? "Press a key" : keyName) {
                    if recording { HotkeyCapture.shared.cancel() }
                    else { HotkeyCapture.shared.begin(slot) }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(recording ? UI.accent : Color.white.opacity(0.10)))
                .overlay(Capsule().stroke(Color.white.opacity(recording ? 0 : 0.12), lineWidth: 1))
                Toggle("", isOn: $isOn).toggleStyle(MacSwitchStyle()).labelsHidden()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            if let warning = plainNavKeyWarning(slot: slot, key: assigned, enabled: isOn, allowInOtherApps: s.allowInOtherApps) {
                Text(warning)
                    .font(.system(size: 11.5)).foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var s = Settings.shared
    var openTour: () -> Void = {}
    var previewWarning = false   // snapshots only: draw the warning over the Settings content
    var snapshotLayout = false   // snapshots only: no ScrollView (ImageRenderer draws ScrollView content blank)
    var allowInOtherAppsPreview: Bool { previewWarning || s.allowInOtherApps }

    var body: some View {
        Group {
        if snapshotLayout { settingsStack } else { ScrollView(.vertical) { settingsStack } }
        }
        .frame(width: 520)
        .frame(height: snapshotLayout ? nil : min(820, ((NSScreen.main ?? NSScreen.screens[0]).visibleFrame.height) - 40))
        .background(UI.bg)
        .environment(\.colorScheme, .dark)
        .onAppear { s.refreshStatus() }
        .overlay {
            if previewWarning {
                ZStack {
                    Color.black.opacity(0.55)
                    F4F5WarningView(confirm: {}, cancel: {})
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(color: .black.opacity(0.5), radius: 18, y: 6)
                }
            }
        }
        .sheet(isPresented: $s.showAllowInOtherAppsWarning) {
            F4F5WarningView(confirm: { s.confirmAllowInOtherAppsWarning() }, cancel: { s.cancelAllowInOtherAppsWarning() })
        }
    }

    var settingsStack: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                BundledImage(name: "AppIconSource").frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Hey Grok").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                    Text("Keyboard shortcuts for Grok voice and your microphone.")
                        .font(.system(size: 12.5)).foregroundStyle(UI.secondary)
                }
                Spacer()
                if !s.accessibilityOK {
                    Label("Accessibility needed", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.orange)
                }
            }
            .padding(.bottom, 20)

            SectionLabel(text: "Flash overlays").padding(.bottom, 8)
            Card {
                SliderRow(symbol: "rectangle.expand.vertical", title: "Flash overlay size",
                          detail: "Size of the Call key and Mute key flash overlays, from 50% to 300%.",
                          value: $s.overlayScale, range: 0.5...3.0, step: 0.05,
                          text: "\(Int((s.overlayScale * 100).rounded()))%")

                RowDivider()
                HStack {
                    Spacer()
                    Button("Reset to defaults") { s.resetDisplayDefaults() }
                        .buttonStyle(.bordered)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }

            SectionLabel(text: "Shortcuts").padding(.top, 20).padding(.bottom, 8)
            Card {
                SettingRow(symbol: "keyboard", title: "Allow in other apps",
                           detail: allowInOtherAppsPreview
                               ? "On: the Call key (\(s.callKey.displayName)) and Mute key (\(s.muteKey.displayName)) work from any app, so they no longer do their normal job in other apps. They always work when Grok Bot or Hey Grok is in front."
                               : "Off: the Call key and Mute key always work when Grok Bot or Hey Grok is in front, and keep their normal job in other apps. Turn on to let them work from any app.",
                           isOn: Binding(get: { s.allowInOtherApps }, set: { s.setAllowInOtherApps($0) }))
                RowDivider()
                HotkeyAssignRow(symbol: "waveform", title: "Call key",
                                detail: "Tap to start a voice chat, tap again to hang up. Default is F4. Click the key, then press a function key, an arrow key, Tab, or a key with modifiers.",
                                slot: "call", keyName: s.callKey.displayName, isOn: $s.callKeyEnabled)
                RowDivider()
                HotkeyAssignRow(symbol: "mic.fill", title: "Mute key",
                                detail: "Tap to mute or unmute. Hold for push-to-talk. Default is F5. Click the key, then press a function key, an arrow key, Tab, or a key with modifiers.",
                                slot: "mute", keyName: s.muteKey.displayName, isOn: $s.muteKeyEnabled)
                RowDivider(inset: 84)
                SettingRow(symbol: "hand.tap.fill", title: "Push-to-talk",
                           detail: "Hold the Mute key about half a second while muted to talk; release to mute again. A shorter tap just unmutes.",
                           indented: true, disabled: !s.muteKeyEnabled, isOn: $s.pttEnabled)
                if !s.hotkeyAssignNote.isEmpty {
                    RowDivider()
                    Text(s.hotkeyAssignNote)
                        .font(.system(size: 11.5)).foregroundStyle(Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                }
                RowDivider()
                HStack {
                    Spacer()
                    Button("Reset keys to defaults") { s.resetHotkeysToDefaults() }
                        .buttonStyle(.bordered)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }

            SectionLabel(text: "Voice").padding(.top, 20).padding(.bottom, 8)
            Card {
                SettingRow(symbol: "rectangle.on.rectangle", title: "On-screen overlays",
                           detail: "Show the big voice and microphone flashes at the bottom right.",
                           isOn: $s.overlaysEnabled)
                RowDivider()
                SettingRow(symbol: "play.circle", title: "Start voice when the Call key opens Grok",
                           detail: "When off, the Call key only opens or brings Grok Bot forward without starting voice.",
                           isOn: $s.startVoiceWhenCallKeyOpens)
                RowDivider()
                SettingRow(symbol: "ear.badge.waveform", title: "Say 'hey Grok'",
                           detail: "Starts a voice chat when none is running, and unmutes a muted call. Pauses while the mic is live. On-device speech recognition.",
                           isOn: $s.wakeWordEnabled)
                RowDivider()
                SettingRow(symbol: "timer", title: "Auto-close audio chats",
                           detail: "End a Grok voice chat after it sits idle. Talking, mute, hotkeys and hey Grok count as activity. Never, or this switch off, leaves the chat open.",
                           isOn: $s.autoCloseEnabled)
                RowDivider()
                AutoCloseChoices()
                RowDivider()
                WakeSensitivityChoices()
                RowDivider()
                SettingRow(symbol: "minus.rectangle", title: "Minimize Grok after hanging up",
                           detail: "When on, Grok minimizes after the Call key ends a voice chat.",
                           isOn: $s.minimizeAfterHangUp)
            }

            SectionLabel(text: "General").padding(.top, 20).padding(.bottom, 8)
            Card {
                SettingRow(symbol: "power", title: "Open at login",
                           detail: s.loginItemNote.isEmpty ? "Start Hey Grok automatically when you log in." : s.loginItemNote,
                           isOn: Binding(get: { s.loginItemOn }, set: { s.setLoginItem($0) }))
            }

            HStack {
                Button(action: openTour) {
                    Label("Show tour again", systemImage: "sparkles")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                Spacer()
                Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")")
                    .font(.system(size: 11)).foregroundStyle(UI.tertiary)
            }
            .padding(.top, 20)
        }
        .padding(UI.pad + 4)
        .frame(width: 520)
        .background(UI.bg)
    }
}

// One-time warning shown before F4 & F5 become the primary Grok hotkeys.
let f4F5WarningItems: [(String, String, String)] = [
    ("globe", "Browsers (Chrome, Safari, Firefox)", "F5 refreshes the page"),
    ("chevron.left.forwardslash.chevron.right", "VS Code and Xcode", "F5 starts run/debug"),
    ("play.rectangle", "PowerPoint", "F5 starts the slideshow"),
    ("arrow.uturn.forward", "Word and Excel", "F4 repeats the last action"),
]

struct F4F5WarningView: View {
    var confirm: () -> Void
    var cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.orange.opacity(0.18))
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(.orange)
                }
                .frame(width: 36, height: 36)
                Text("Allow these keys in other apps?")
                    .font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("The Call key (\(Settings.shared.callKey.displayName)) and Mute key (\(Settings.shared.muteKey.displayName)) already work whenever Grok Bot or Hey Grok is in front. Turning this on takes over those keys in every other app too. While F4 and F5 are the defaults, these shortcuts in other apps will stop working:")
                .font(.system(size: 12.5)).foregroundStyle(UI.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(f4F5WarningItems.enumerated()), id: \.offset) { i, it in
                    if i > 0 { RowDivider(inset: 46) }
                    HStack(spacing: 12) {
                        Image(systemName: it.0).font(.system(size: 13, weight: .semibold)).foregroundStyle(UI.accent)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(it.1).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                            Text(it.2).font(.system(size: 12)).foregroundStyle(UI.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(UI.card))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(UI.cardStroke, lineWidth: 1))
            Text("You can turn this off anytime in Settings. F18 and Command+Shift+0 keep working either way.")
                .font(.system(size: 11.5)).foregroundStyle(UI.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Spacer()
                Button("Cancel", action: cancel).buttonStyle(.bordered).keyboardShortcut(.cancelAction)
                Button("Enable", action: confirm).buttonStyle(.borderedProminent).tint(UI.accent)
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.regular)
        }
        .padding(20)
        .frame(width: 440)
        .background(UI.bg)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Tour

struct TourPage {
    let image: String?
    let symbol: String?
    let title: String
    let body: String
    let points: [(String, String)]
}

let tourPages: [TourPage] = [
    TourPage(image: "LogoWithText", symbol: nil, title: "Welcome to Hey Grok",
             body: "Your keyboard shortcuts for Grok voice chat and your microphone, all in one small menu-bar app.",
             points: [("menubar.rectangle", "Look for the Grok face in the menu bar"),
                      ("hand.tap", "Click it for Settings and this tour")]),
    TourPage(image: "grok-logo-green", symbol: nil, title: "The Call key starts and ends voice",
             body: "The Call key defaults to F4 and can be changed in Settings. It brings Grok Bot forward and toggles voice.",
             points: [("1.circle", "Tap the Call key once, or say hey Grok, to start voice chat"),
                      ("2.circle", "Tap the Call key again to end it"),
                      ("hand.raised", "A quick second press is ignored, so a double tap won't flip it back"),
                      ("macwindow", "Works when Grok Bot or Hey Grok is in front, and brings Grok Bot forward"),
                      ("play.circle", "\"Start voice when the Call key opens Grok\" can make it only bring Grok forward")]),
    TourPage(image: nil, symbol: "mic.fill", title: "The Mute key controls your microphone",
             body: "The Mute key defaults to F5 and can be changed in Settings. Clicking the menu-bar icon does the same; right-click opens the menu.",
             points: [("hand.tap", "Tap the Mute key to mute or unmute"),
                      ("hand.point.up.left", "Hold the Mute key to talk while muted, then release to mute again")]),
    TourPage(image: "AppIconSource", symbol: nil, title: "The icon shows voice",
             body: "A green-to-red Grok face with a white microphone.",
             points: [("circle.fill", "Green means voice is on"),
                      ("circle.fill", "Red means voice is off"),
                      ("mic.fill", "The microphone means voice")]),
    TourPage(image: nil, symbol: "slider.horizontal.3", title: "Make it yours in Settings",
             body: "Each feature switches on and off on its own, and changes apply right away.",
             points: [("switch.2", "Turn the Call key, Mute key, push-to-talk or overlays off"),
                      ("keyboard", "Call key defaults to F4 and Mute key defaults to F5. In Settings you can assign a function key, an arrow key, Tab, or a key with modifiers"),
                      ("ear.badge.waveform", "\"Hey Grok\" starts a call, or unmutes when the mic is muted"),
                      ("timer", "Auto-close idle voice chats after 1, 5, 10, 15, 30, 45 or 60 minutes, or never"),
                      ("minus.rectangle", "Optional: minimize Grok after the Call key hangs up (off by default)"),
                      ("power", "Open at login. Reset to defaults restores auto-close to 15 minutes and the keys to F4 and F5")]),
]

struct TourView: View {
    @State var page: Int
    var finish: () -> Void = {}
    var skip: () -> Void = {}

    var body: some View {
        let p = tourPages[page]
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if page < tourPages.count - 1 {
                    Button("Skip", action: skip).buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(UI.secondary)
                }
            }
            .frame(height: 16)

            ZStack {
                if p.image != "LogoWithText" {
                    RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white.opacity(0.04))
                        .frame(width: 168, height: 168)
                }
                if let img = p.image {
                    BundledImage(name: img).frame(width: img == "LogoWithText" ? 176 : 132, height: img == "LogoWithText" ? 220 : 132)
                        .clipShape(RoundedRectangle(cornerRadius: img == "AppIconSource" ? 30 : 0, style: .continuous))
                } else if let sym = p.symbol {
                    Image(systemName: sym).font(.system(size: 64, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                }
            }
            .padding(.top, 8)

            if p.image != "LogoWithText" {
                Text(p.title).font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
                    .padding(.top, 24)
            }
            Text(p.body).font(.system(size: 13.5)).foregroundStyle(UI.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 440)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(p.points.enumerated()), id: \.offset) { i, pt in
                    HStack(spacing: 12) {
                        let tint: Color = (page == 4 && i == 0) ? UI.green : (page == 4 && i == 1) ? UI.red : UI.accent
                        Image(systemName: pt.0).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
                            .frame(width: 20)
                        Text(pt.1).font(.system(size: 13)).foregroundStyle(.white.opacity(0.88))
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 440)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(UI.card))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UI.cardStroke, lineWidth: 1))
            .padding(.top, 20)

            Spacer(minLength: 16)

            HStack {
                Button("Back") { if page > 0 { page -= 1 } }
                    .buttonStyle(.bordered).opacity(page > 0 ? 1 : 0).disabled(page == 0)
                Spacer()
                HStack(spacing: 6) {
                    ForEach(0..<tourPages.count, id: \.self) { i in
                        Circle().fill(i == page ? Color.white : Color.white.opacity(0.25)).frame(width: 6, height: 6)
                    }
                }
                Spacer()
                Button(page == tourPages.count - 1 ? "Open Settings" : "Next") {
                    if page < tourPages.count - 1 { page += 1 } else { finish() }
                }
                .buttonStyle(.borderedProminent).tint(UI.accent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 560, height: 640)
        .background(UI.bg)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Windows

final class WindowManager: NSObject, NSWindowDelegate {
    static let shared = WindowManager()
    var settingsWindow: NSWindow?
    var tourWindow: NSWindow?
    var statusTimer: Timer?

    func makeWindow<V: View>(_ view: V, title: String) -> NSWindow {
        let host = NSHostingController(rootView: view)
        let w = NSWindow(contentViewController: host)
        w.title = title
        w.styleMask = [.titled, .closable, .fullSizeContentView]
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.backgroundColor = NSColor(srgbRed: 0.09, green: 0.09, blue: 0.10, alpha: 1)
        w.appearance = NSAppearance(named: .darkAqua)
        w.center()
        w.delegate = self
        return w
    }

    func showSettings() {
        if settingsWindow == nil {
            settingsWindow = makeWindow(SettingsView(openTour: { WindowManager.shared.showTour() }), title: "Hey Grok Settings")
        }
        Settings.shared.refreshStatus()
        NSApp.activate(ignoringOtherApps: true)
        if let w = settingsWindow {
            // Keep the window inside the visible screen (clear of the menu bar and Dock) and center it there.
            let vf = (w.screen ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            var f = w.frame
            f.size.height = min(f.size.height, vf.height - 16)
            f.size.width = min(f.size.width, vf.width - 16)
            f.origin.x = vf.midX - f.size.width / 2
            f.origin.y = vf.midY - f.size.height / 2
            w.setFrame(f, display: true)
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        statusTimer?.invalidate()
        statusTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in Settings.shared.refreshStatus() }
    }

    func showTour() {
        tourWindow?.close()
        tourWindow = makeWindow(TourView(page: 0,
                                         finish: { WindowManager.shared.endTour() },
                                         skip: { WindowManager.shared.endTour() }), title: "Welcome to Hey Grok")
        NSApp.activate(ignoringOtherApps: true)
        tourWindow?.makeKeyAndOrderFront(nil)
    }

    func endTour() {
        Settings.shared.tourDone = true
        tourWindow?.close()
        showSettings()
    }

    func windowWillClose(_ n: Notification) {
        if let w = n.object as? NSWindow, w == tourWindow { Settings.shared.tourDone = true }
        if let w = n.object as? NSWindow, w == settingsWindow {
            statusTimer?.invalidate()
            HotkeyCapture.shared.cancel()
        }
    }
}
