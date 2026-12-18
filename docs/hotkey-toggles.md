# Hotkey toggles: turning each shortcut on or off

<p align="center"><img src="../assets/settings.png" alt="Hey Grok Settings, Shortcuts section" width="380"></p>

Every shortcut in Hey Grok has its own switch, and changes apply right away. Open **Settings…** from the menu bar menu.

## Shortcuts section

### Allow F4 & F5 in other apps (off by default)
Decides whether the physical F4 and F5 keys act in apps other than Grok Bot and Hey Grok. See [F4 & F5 behavior](f4-f5-behavior.md).

### F4 voice toggle (on by default)
> Tap F4 from any app to bring Grok Bot forward and start voice. Tap again to end it.

- Switches F4 **and** the **F18** fallback on or off together.
- When off, F4 is passed through to the app in front.

### F5 microphone (on by default)
> Tap F5 to mute or unmute Grok's mic from any app during a call. Click the menu-bar icon to do the same.

- Switches F5 **and** the **Command+Shift+0** fallback on or off together.
- When off, F5 is passed through.

### Push-to-talk (on by default)
> Hold F5 about half a second while muted to talk; release to mute again. A shorter tap just unmutes.

- Sits under F5 microphone and is unavailable when F5 microphone is off.
- When off, F5 is only a tap: mute or unmute, and it stays there.
- A tap while the mic is live always mutes and stays muted. Release does not turn the mic back on. Only a real hold that started while muted, with this switch on, mutes again when you let go.

The descriptions above quote the Settings text. Note that "from any app" depends on **Allow F4 & F5 in other apps**: by default the physical F4 and F5 keys act only when Grok Bot or Hey Grok is in front, while the fallbacks always work from any app.

## Fallback shortcuts

| Shortcut | Same as | Works from |
|---|---|---|
| **F18** | F4 | Any app, always |
| **Command+Shift+0** | F5 | Any app, always (during a call) |

The fallbacks don't depend on **Allow F4 & F5 in other apps**. They're registered only while their matching toggle (F4 voice toggle or F5 microphone) is on.

On keyboards without an F18 key, F18 is mainly useful if another tool or a programmable keyboard sends it.

## Voice section

| Setting | Default | What it does |
|---|---|---|
| On-screen overlays | On | Shows the big voice and microphone flashes at the bottom right |
| Start voice when F4 opens Grok | On | When off, F4 only opens or brings Grok Bot forward without starting voice |
| Say 'hey Grok' | On | Starts a voice chat when none is running, and unmutes a muted call. Pauses while the mic is live. See [Wake word](wake-word.md) |
| Wake word sensitivity | Normal | Low, Normal, or High. Normal boosts quiet speech for a normal voice across a room |
| Auto-close audio chats | On | Hangs up a voice chat after it sits idle. Turn off, or choose Never, to leave chats open |
| Close after | 15 minutes | 1 minute, 5 minutes, 10 minutes, 15 minutes, 30 minutes, 45 minutes, 60 minutes, or Never |
| Minimize Grok after hanging up | Off | When on, Grok minimizes after F4 ends a voice chat |

## Flash overlays

**Flash overlay size** scales the F4 and F5 flashes from 50% to 300%. **Reset to defaults** puts the size back to 100%, turns **Start voice when F4 opens Grok** back on, sets **Auto-close audio chats** back to on with **15 minutes**, and sets **Wake word sensitivity** back to **Normal**.

## Auto-close

**Settings > Voice > Auto-close audio chats** (on by default) hangs up a Grok voice chat after it sits idle. **Close after** is one of:

**1 minute**, **5 minutes**, **10 minutes**, **15 minutes**, **30 minutes**, **45 minutes**, **60 minutes**, **Never**

**Never** is last. The default is **15 minutes**. Talking, mute and unmute, F4, F5, push-to-talk, a menu-bar mic click, and "hey Grok" reset the idle timer. While the mic is unmuted, speech recognition stays paused and Hey Grok only measures loudness, so a conversation still counts as activity. When the idle time is up, Hey Grok hangs up the same way F4 does and logs `auto-close: idle for …, ending voice chat`. **Never**, or the switch off, does nothing.

## Checking status

The menu bar menu shows **F4 voice toggle** and **F5 microphone** as On or Off.

---

More guides: [Wake word](wake-word.md) · [F4 & F5 behavior](f4-f5-behavior.md) · [Menu bar icon](menu-bar-icon.md) · [Permissions](permissions.md)
