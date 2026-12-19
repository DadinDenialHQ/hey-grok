# Hotkey toggles: turning each shortcut on or off

<p align="center"><img src="../assets/settings.png" alt="Hey Grok Settings, Shortcuts section" width="380"></p>

Every shortcut in Hey Grok has its own switch, and changes apply right away. Open **Settings…** from the menu bar menu.

The **Call key** defaults to **F4**. The **Mute key** defaults to **F5**. Click either key in Settings and press a function key, an arrow key, Tab, or a key with Command, Control, Option, or Shift, to assign a different one. The two keys cannot be the same. **Reset keys to defaults** restores F4 and F5. A plain arrow or Tab keeps a warning under that key for as long as it is assigned.

## Shortcuts section

### Allow in other apps (off by default)
Decides whether the Call key and Mute key act in apps other than Grok Bot and Hey Grok. See [Call key and Mute key behavior](f4-f5-behavior.md).

### Call key (on by default, default key F4)
> Tap to start a voice chat, tap again to hang up.

- Switches the Call key **and** the **F18** fallback on or off together.
- When off, the Call key is passed through to the app in front.

### Mute key (on by default, default key F5)
> Tap to mute or unmute. Hold for push-to-talk. Click the menu-bar icon to do the same.

- Switches the Mute key **and** the **Command+Shift+0** fallback on or off together.
- When off, the Mute key is passed through.

### Push-to-talk (on by default)
> Hold the Mute key about half a second while muted to talk; release to mute again. A shorter tap just unmutes.

- Sits under Mute key and is unavailable when Mute key is off.
- When off, the Mute key is only a tap: mute or unmute, and it stays there.
- A tap while the mic is live always mutes and stays muted. Release does not turn the mic back on. Only a real hold that started while muted, with this switch on, mutes again when you let go.

The descriptions above quote the Settings text. Note that "from any app" depends on **Allow in other apps**: by default the Call key and Mute key act only when Grok Bot or Hey Grok is in front, while the fallbacks always work from any app.

## Fallback shortcuts

| Shortcut | Same as | Works from |
|---|---|---|
| **F18** | Call key | Any app, always |
| **Command+Shift+0** | Mute key | Any app, always (during a call) |

The fallbacks don't depend on **Allow in other apps**. They're registered only while their matching toggle (Call key or Mute key) is on.

On keyboards without an F18 key, F18 is mainly useful if another tool or a programmable keyboard sends it.

## Voice section

| Setting | Default | What it does |
|---|---|---|
| On-screen overlays | On | Shows the big voice and microphone flashes at the bottom right |
| Start voice when the Call key opens Grok | On | When off, the Call key only opens or brings Grok Bot forward without starting voice |
| Say 'hey Grok' | On | Starts a voice chat when none is running, and unmutes a muted call. Pauses while the mic is live. See [Wake word](wake-word.md) |
| Wake word sensitivity | Normal | Low, Normal, or High. Normal boosts quiet speech for a normal voice across a room |
| Auto-close audio chats | On | Hangs up a voice chat after it sits idle. Turn off, or choose Never, to leave chats open |
| Close after | 15 minutes | 1 minute, 5 minutes, 10 minutes, 15 minutes, 30 minutes, 45 minutes, 60 minutes, or Never |
| Minimize Grok after hanging up | Off | When on, Grok minimizes after the Call key ends a voice chat |

## Flash overlays

**Flash overlay size** scales the Call key and Mute key flashes from 50% to 300%. **Reset to defaults** puts the size back to 100%, turns **Start voice when the Call key opens Grok** back on, sets **Auto-close audio chats** back to on with **15 minutes**, sets **Wake word sensitivity** back to **Normal**, and puts the Call key and Mute key back to **F4** and **F5**.

## Auto-close

**Settings > Voice > Auto-close audio chats** (on by default) hangs up a Grok voice chat after it sits idle. **Close after** is one of:

**1 minute**, **5 minutes**, **10 minutes**, **15 minutes**, **30 minutes**, **45 minutes**, **60 minutes**, **Never**

**Never** is last. The default is **15 minutes**. Talking, mute and unmute, the Call key, the Mute key, push-to-talk, a menu-bar mic click, and "hey Grok" reset the idle timer. While the mic is unmuted, speech recognition stays paused and Hey Grok only measures loudness, so a conversation still counts as activity. When the idle time is up, Hey Grok hangs up the same way the Call key does and logs `auto-close: idle for …, ending voice chat`. **Never**, or the switch off, does nothing.

## Checking status

The menu bar menu shows **Call key** and **Mute key**, with the assigned key, as On or Off.

---

More guides: [Wake word](wake-word.md) · [Call key and Mute key behavior](f4-f5-behavior.md) · [Menu bar icon](menu-bar-icon.md) · [Permissions](permissions.md)
