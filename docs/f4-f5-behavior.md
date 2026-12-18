# F4 & F5 behavior: where the keys work

<p align="center"><img src="../assets/settings.png" alt="Hey Grok Settings with Allow F4 &amp; F5 in other apps switched off" width="380"></p>

F4 starts and ends a Grok voice chat. F5 mutes and unmutes your mic during a call. But F4 and F5 also have everyday jobs in other apps: F5 refreshes a web page, starts a slideshow, and so on. Hey Grok lets you choose who gets the keys.

## The rule

- **Grok Bot or Hey Grok is in front:** F4 and F5 always act as Grok shortcuts. Hey Grok counts as in front when its own windows, such as Settings, are in front.
- **Any other app is in front:** F4 and F5 act as Grok shortcuts **only if "Allow F4 & F5 in other apps" is on**. Otherwise they go to that app untouched and do their normal job.

## The setting

**Settings > Shortcuts > Allow F4 & F5 in other apps** (off by default)

- **Off:** "F4 and F5 always work when Grok Bot or Hey Grok is in front, and work normally in other apps. Turn on to let them work from any app."
- **On:** "F4 and F5 work from any app, so they no longer do their normal job in other apps. They always work when Grok Bot or Hey Grok is in front."

## The one-time warning

The first time you switch it on, Hey Grok asks **"Allow F4 & F5 in other apps?"** and lists the shortcuts that will stop working in other apps:

| App | What stops working |
|---|---|
| Browsers (Chrome, Safari, Firefox) | F5 refreshes the page |
| VS Code and Xcode | F5 starts run/debug |
| PowerPoint | F5 starts the slideshow |
| Word and Excel | F4 repeats the last action |

- **Enable** turns it on. **Cancel** leaves it off.
- The warning is shown only once. After you've confirmed it, switching it on again applies right away.
- Switching it off always applies right away.
- You can turn it off anytime in Settings.

<p align="center"><img src="../assets/settings-f4f5-warning.png" alt="The one-time warning before allowing F4 and F5 in other apps" width="380"></p>

## Want global shortcuts without giving up F4 and F5?

The fallback shortcuts **F18** (same as F4) and **Command+Shift+0** (same as F5) work from any app whether the setting is on or off. The warning says so too: "F18 and Command+Shift+0 keep working either way."

## What each key does when it acts

**F4**
- Brings Grok Bot forward, launching it if needed. A window that is already visible is not raised. A hidden or minimized window is raised, and a missing window is reopened.
- Starts voice by clicking the center of **Start voice chat**. If that does not flip the button within about 2 seconds, Hey Grok presses it through Accessibility once. Hanging up still uses the Accessibility press.
- Saying **"hey Grok"** with no call running starts voice the same way. See [Wake word](wake-word.md).
- A second press within 0.5 seconds is ignored.
- If **"Start voice when F4 opens Grok"** is off and Grok Bot wasn't in front, F4 only brings Grok Bot forward.

**F5**
- Does nothing unless a Grok call is running. The Dictation key is swallowed even then, and Hey Grok logs "F5 ignored (no call)" instead of opening Siri. Plain F5 still reaches the front app when there is no call.
- Mute, unmute, and Hang up are mouse clicks on the button center. Accessibility press is only the fallback if the button title does not change.
- Tap while muted: mic goes live. Tap while live: mic mutes.
- A tap mutes or unmutes and stays there. Hold about half a second or more while muted, with **Push-to-talk** on: talk while held, muted again on release. A tap while the mic is live mutes and stays muted.

## Other details

- Hey Grok recognizes both kinds of F4/F5 press: the Spotlight (F4) and Dictation (F5) keys on Apple keyboards, and plain F4/F5 when "Use F1, F2, etc. keys as standard function keys" is turned on. With plain F4/F5, holding Fn, Command, Control, Option or Shift keeps the key normal.
- When F4 or F5 is captured, Hey Grok swallows it so Spotlight or Dictation doesn't also open.
- If **F4 voice toggle** or **F5 microphone** is switched off in Settings, that key is passed through.

---

More guides: [Wake word](wake-word.md) · [Menu bar icon](menu-bar-icon.md) · [Permissions](permissions.md) · [Hotkey toggles](hotkey-toggles.md)
