# Menu bar icon: see your call at a glance

<p align="center"><img src="../assets/grok-voice-icon-1024.png" alt="Hey Grok app icon" width="140"></p>

Hey Grok lives in the menu bar. There's no Dock icon, and the icon itself tells you what's going on with your Grok voice call.

## What the icon shows

| Menu bar shows | Meaning |
|---|---|
| The Hey Grok app icon | No call is running |
| A green Grok face with the word **live** in green | A call is running and Grok's mic is live |
| A red Grok face with the word **muted** in red | A call is running and Grok's mic is muted |

Hey Grok checks Grok Bot's state about every half second without pressing anything, in one Accessibility read. A call counts as running when Grok Bot shows **Hang up** or its in-call mute button, and the mic state comes from that mute button. If Grok Bot isn't running, the icon shows the normal app icon.

Hovering over the icon shows "Hey Grok", "Grok Live" or "Muted".

## Clicking the icon

- **Click during a call:** mutes or unmutes Grok's mic, from any app, without bringing Grok Bot forward. The mic flash overlay shows the result.
- **Right-click, Control-click or Option-click:** opens the menu, even during a call.
- **Any click when no call is running:** opens the menu.

## The menu

- **Hey Grok** (header)
- **Call key F4 · On/Off** (shows whichever key is assigned; F4 is the default)
- **Mute key F5 · On/Off** (shows whichever key is assigned; F5 is the default)
- **Accessibility not granted**, shown only when Accessibility permission is missing. Choosing it opens the Accessibility settings.
- **Settings…** (Command+,)
- **Show Tour**
- **Quit Hey Grok** (Command+Q)

## Hiding the icon

If you ever want the Hey Grok icon out of the menu bar, quit Hey Grok from its menu. Keep in mind that quitting also turns off the Call key and Mute key shortcuts, the fallback shortcuts, and the wake word (so "hey Grok" will no longer start or unmute a call). Idle auto-close stops too, because Hey Grok is no longer running. To stop it coming back at login, turn off **Settings > General > Open at login**.

---

More guides: [Wake word](wake-word.md) · [Call key and Mute key behavior](f4-f5-behavior.md) · [Permissions](permissions.md) · [Hotkey toggles](hotkey-toggles.md)
