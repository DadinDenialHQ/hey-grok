<p align="center"><img src="assets/grok-voice-logo-with-text.png" alt="Hey Grok logo" width="220"></p>

# Hey Grok

**Hey Grok** is a small macOS menu bar companion for **Grok Bot**. It gives Grok Bot's voice chat and microphone a set of keyboard shortcuts, keeps an eye on your call from the menu bar, starts or unmutes a chat when you say "hey Grok", and can hang up after the chat sits idle. It lives only in the menu bar (no Dock icon) and works by pressing Grok Bot's own buttons through macOS Accessibility.

- **Call key** starts and ends a Grok voice chat. The default is **F4**, and you can assign another key in Settings.
- **Mute key** mutes and unmutes Grok's mic during a call, and holding it works as push-to-talk. The default is **F5**, and you can assign another key in Settings.
- **Say "hey Grok"** to start a voice chat, or to unmute while a call is muted.
- **Auto-close** hangs up an idle voice chat. The default is 15 minutes.
- **The menu bar icon** shows whether a call is live or muted.

Requires macOS 13 or later and Grok Bot installed in Applications. Current version: 1.3.1.

## Always there, in the menu bar

Hey Grok runs quietly in the background once it opens, and by default it starts automatically when you log in. It watches Grok Bot's call state about twice a second (read-only) and updates its menu bar icon to match.

## Call key and Mute key

The **Call key** defaults to **F4** and the **Mute key** defaults to **F5**. In **Settings > Shortcuts**, click either key and press a function key, an arrow key, Tab, or a key with Command, Control, Option, or Shift, to assign it. Other plain keys, such as letters, numbers, Space, and Return, are not accepted. The two keys cannot be the same. **Reset keys to defaults** puts them back to F4 and F5. A plain arrow or Tab shows a warning under that key: the Call key is caught whenever Hey Grok catches it, and the Mute key is caught only during a call. If **Allow in other apps** is on, a caught key stops working normally in every app. If it is off, the key is caught only when Grok Bot or Hey Grok is in front.

While the defaults are in place, Hey Grok reads the physical F4 (Spotlight/search) and F5 (Dictation/mic) keys directly, so no keyboard remapping tool is needed. Which app is in front decides whether the keys act:

| Where you are | Call key | Mute key |
|---|---|---|
| Grok Bot is in front | Starts or ends voice | Controls the mic during a call |
| Hey Grok is in front (for example its Settings window) | Starts or ends voice | Controls the mic during a call |
| Any other app, **default setting** | Keeps its normal job in that app | Keeps its normal job in that app |
| Any other app, **"Allow in other apps" on** | Starts or ends voice | Controls the mic during a call |

**Call key (voice toggle, default F4)**
- Brings Grok Bot forward (launches it if it isn't running, unhides it and unminimizes its windows), then presses **"Hang up"** if a call is running, or starts voice otherwise. If the message bar already has typed text, the Call key sets that text aside, starts voice, then restores the text. The clipboard is used only if Accessibility cannot edit the bar, and is restored afterward. It never sends the text.
- Shows a green Grok face with **VOICE ON**, or a red one with **VOICE OFF**, in the bottom-right corner.
- A second press within 0.5 seconds is ignored, so a double tap won't flip the call back.
- If **"Start voice when the Call key opens Grok"** is off and Grok Bot wasn't in front, the Call key only brings Grok Bot forward.
- If **"Minimize Grok after hanging up"** is on, Grok Bot's windows minimize about 0.3 seconds after the Call key ends a call.

**Mute key (microphone, default F5)**
- Only does something during an active Grok call. While the Mute key is the default F5, the Dictation key is always swallowed, so it does not open Siri when no call is running. Plain F5, when function keys are standard, still goes to the app in front if there is no call.
- Reads Grok Bot's own mute button, so it always follows what Grok is really doing.
- Tap while muted: the mic goes live and stays live (**LIVE**).
- Tap while live: the mic mutes (**MUTED**).
- A tap mutes or unmutes and stays there. Holding about half a second or more while muted (with **Push-to-talk** on) keeps the mic live while held (**PUSH TO TALK**) and mutes again when you let go. A tap while the mic is live mutes and stays muted.

## Opt-in: Allow in other apps

This setting is **off by default**. While it's off, the Call key and Mute key always work when Grok Bot or Hey Grok is in front, and they keep their normal jobs in every other app.

Turning it on lets those keys work from any app. The first time, Hey Grok shows a one-time warning. While F4 and F5 are still the defaults, the warning lists shortcuts in other apps that will stop working:

| App | What F4 or F5 normally does |
|---|---|
| Browsers (Chrome, Safari, Firefox) | F5 refreshes the page |
| VS Code and Xcode | F5 starts run/debug |
| PowerPoint | F5 starts the slideshow |
| Word and Excel | F4 repeats the last action |

Choose **Enable** to turn it on, or **Cancel** to leave it off. You can turn it off again at any time in Settings. See [Call key and Mute key behavior](docs/f4-f5-behavior.md).

<p align="center"><img src="assets/settings.png" alt="Hey Grok Settings with Allow F4 &amp; F5 in other apps switched off" width="380"></p>

<p align="center"><img src="assets/settings-f4f5-warning.png" alt="One-time warning shown before allowing F4 and F5 in other apps" width="380"></p>

## Fallback hotkeys

Hey Grok also listens for two fallback shortcuts, which work **from any app** no matter what the "Allow in other apps" setting is:

- **F18**: same as the Call key (start or end voice).
- **Command+Shift+0**: same as the Mute key (mute, unmute, push-to-talk).

They're handy if you leave the opt-in off but still want a global shortcut. Each one is only registered while its matching setting (**Call key** or **Mute key**) is on. See [Hotkey toggles](docs/hotkey-toggles.md).

## Menu bar logo and status

| Menu bar shows | Meaning |
|---|---|
| The Hey Grok app icon | No call is running |
| Green Grok face with **live** | A call is running and Grok's mic is live |
| Red Grok face with **muted** | A call is running and Grok's mic is muted |

- **Click** the icon during a call to mute or unmute, from any app, without bringing Grok Bot forward.
- **Right-click**, Control-click or Option-click (or any click when no call is running) to open the menu: Call key and Mute key on/off status, Settings, Show Tour and Quit Hey Grok.

See [Menu bar icon](docs/menu-bar-icon.md).

## Wake word

With **"Say 'hey Grok'"** on (the default), Hey Grok listens for "hey Grok" whenever no call is running, and again while a call is muted. "Hey" and "Grok" count as soon as both have been heard, even when speech recognition delivers them as separate partials. Hearing it with no call brings Grok Bot forward (opening its window if it is hidden, minimized, or on another Space) and starts voice, the same way the Call key does. Hearing it during a muted call unmutes the mic. Listening pauses while the mic is live, and resumes when the mic is muted or the call ends. It never mutes a live mic and never hangs up.

**Wake word sensitivity** is **Low**, **Normal**, or **High**. **Normal** is the default: quiet speech is boosted so a normal speaking voice can reach the recognizer from across a room, while ordinary phrases such as "a rock" still do not trigger. **Low** is for close, clear speech and does less boosting. **High** boosts further and also treats "grok" after any short word as the wake phrase. Speech is recognized on your Mac only; nothing is sent to Apple. See [Wake word](docs/wake-word.md).

## Auto-close idle voice chats

**Settings > Voice > Auto-close audio chats** is on by default. **Close after** offers **1 minute**, **5 minutes**, **10 minutes**, **15 minutes**, **30 minutes**, **45 minutes**, **60 minutes**, and **Never** (last). The default is **15 minutes**.

Talking, mute and unmute, the Call key, the Mute key, push-to-talk, the menu-bar mic click, and "hey Grok" all count as activity. When a chat stays quiet for the time you picked, Hey Grok hangs up through the same path the Call key uses and writes a line to the log. **Never**, or switching **Auto-close audio chats** off, leaves the chat open. **Reset to defaults** turns auto-close back on, restores **15 minutes**, and puts the Call key and Mute key back to **F4** and **F5**.

## Settings

Open **Settings…** from the menu bar menu (or press Command+, while the menu is open). Changes apply right away.

| Section | Setting | Default |
|---|---|---|
| Flash overlays | Flash overlay size (50% to 300%), with Reset to defaults | 100% |
| Shortcuts | Allow in other apps | Off |
| Shortcuts | Call key | F4 |
| Shortcuts | Mute key | F5 |
| Shortcuts | Push-to-talk (under Mute key) | On |
| Voice | On-screen overlays | On |
| Voice | Start voice when the Call key opens Grok | On |
| Voice | Say 'hey Grok' | On |
| Voice | Wake word sensitivity | Normal (also Low or High) |
| Voice | Auto-close audio chats | On |
| Voice | Close after | 15 minutes. Choices: 1 minute, 5, 10, 15, 30, 45, 60, or Never |
| Voice | Minimize Grok after hanging up | Off |
| General | Open at login | On |

The first time Hey Grok opens, a short tour walks through the Call key (default F4), the Mute key (default F5), the icon and Settings. **Show tour again** brings it back.

## Permissions

- **Accessibility** is required. Hey Grok uses it to press Grok Bot's buttons and to restore or minimize its windows. Without it, Settings shows "Accessibility needed" and the menu shows "Accessibility not granted".
- **Microphone** and **Speech Recognition** are asked for only when the wake word is on and starts listening (no call running, or a call with the mic muted).
- **Input Monitoring** isn't normally needed. Hey Grok asks for it only if macOS refuses to let it watch the Call key and Mute key.

See [Permissions](docs/permissions.md).

## Build and install

You need a Mac with the Xcode Command Line Tools (which provide /usr/bin/swiftc).

~~~bash
git clone https://github.com/DadinDenialHQ/hey-grok.git
cd <repository folder>
./build.sh
~~~

build.sh creates "Hey Grok.app" in the same folder. It doesn't install or launch anything.

1. Quit any older copy of Hey Grok (or Grok Voice / Grok Key) from its menu bar icon.
2. Drag **"Hey Grok.app"** into Applications.
3. Open it. Because it isn't notarized, macOS may warn that it can't check the app: right-click it and choose **Open**, or allow it in System Settings > Privacy & Security.
4. Allow **Accessibility** when macOS asks, or add Hey Grok under System Settings > Privacy & Security > Accessibility.
5. If you used Hammerspoon or Karabiner for F4 and F5 before, turn those rules off so a key press doesn't fire twice.

Activity is logged to ~/Library/Logs/GrokVoice.log.

**Snapshots without launching:** "Hey Grok.app/Contents/MacOS/GrokVoice" --snapshot <folder> renders the overlays, Settings, the warning, the tour and the menu to PNG files. Nothing is shown and no hotkeys are registered.

## Settings guides

- [Wake word](docs/wake-word.md)
- [Call key and Mute key behavior](docs/f4-f5-behavior.md)
- [Menu bar icon](docs/menu-bar-icon.md)
- [Permissions](docs/permissions.md)
- [Hotkey toggles](docs/hotkey-toggles.md)

## Source layout

| File | What it is |
|---|---|
| main.swift | Launch flags and app entry |
| Log.swift | Log file helper and shared timings |
| SettingsStore.swift | Saved settings, including a one-time read of the old F4/F5 setting names |
| Hotkeys.swift | Assigned keys, Settings key recording, event tap, and fallback hotkeys |
| GrokAccessibility.swift | One Accessibility snapshot of Grok Bot, plus window reveal and mouse clicks |
| VoiceSession.swift | Call key, wake word, and auto-close start or hang up |
| TypedTextStart.swift | Start voice when the message bar already has text, then restore that text |
| MicKey.swift | Mute key, push-to-talk, and menu-bar mic click |
| WakeWord.swift | "hey Grok" listening and matching |
| AutoClose.swift | Idle hang-up |
| Overlays.swift | Corner flashes and the menu bar icon |
| SettingsUI.swift | Settings, tour, and windows |
| AppDelegate.swift | Menu bar, launch, and snapshot rendering |
| Info.plist | App bundle information |
| build.sh | Builds "Hey Grok.app" from every Swift file above |
| assets/ | App icon, logo, overlay faces and Settings screenshots |
| docs/ | Settings guides |

## Prebuilt Install Guide & Helper Script

- [`Hey Grok - Install Guide.pdf`](Hey%20Grok%20-%20Install%20Guide.pdf) — step-by-step macOS install and permissions walkthrough
- [`install.sh`](install.sh) — quick helper script to install `Hey Grok.app` into `/Applications`
- [Latest release](https://github.com/DadinDenialHQ/hey-grok/releases/latest)
