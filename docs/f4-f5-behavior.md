# Call key and Mute key: where the keys work

<p align="center"><img src="../assets/settings.png" alt="Hey Grok Settings with Allow in other apps switched off" width="380"></p>

The **Call key** starts and ends a Grok voice chat. The **Mute key** mutes and unmutes your mic during a call. The defaults are **F4** and **F5**, and either key can be changed in Settings. Those keys also have everyday jobs in other apps: F5 refreshes a web page, starts a slideshow, and so on. Hey Grok lets you choose who gets the keys.

## Assigning a key

**Settings > Shortcuts > Call key** and **Mute key**.

- Click the key shown on the right, then press the new key.
- A function key, an arrow key, or Tab can be assigned on its own. Any other key needs Command, Control, Option, or Shift.
- A plain arrow or Tab shows a warning under that key while it stays assigned. The Call key is swallowed whenever Hey Grok catches it. The Mute key is swallowed only during a Grok call, and with no call it still does its normal job. If **Allow in other apps** is on, a caught key stops working normally in every app. If it is off, the key is caught only when Grok Bot or Hey Grok is in front.
- The Call key and the Mute key cannot be the same key. Hey Grok keeps the previous key and says so.
- **Reset keys to defaults** puts the Call key back to F4 and the Mute key back to F5.
- Escape cancels while a key is waiting for a press.

## The rule

- **Grok Bot or Hey Grok is in front:** the Call key and Mute key always act as Grok shortcuts. Hey Grok counts as in front when its own windows, such as Settings, are in front.
- **Any other app is in front:** those keys act as Grok shortcuts **only if "Allow in other apps" is on**. Otherwise they go to that app untouched and do their normal job.

## The setting

**Settings > Shortcuts > Allow in other apps** (off by default)

- **Off:** the Call key and Mute key always work when Grok Bot or Hey Grok is in front, and keep their normal job in other apps.
- **On:** those keys work from any app, so they no longer do their normal job in other apps. They always work when Grok Bot or Hey Grok is in front.

## The one-time warning

The first time you switch it on, Hey Grok asks **"Allow these keys in other apps?"**. While F4 and F5 are still the defaults, it lists the shortcuts that will stop working in other apps:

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

<p align="center"><img src="../assets/settings-f4f5-warning.png" alt="The one-time warning before allowing the keys in other apps" width="380"></p>

## Want global shortcuts without giving up the normal keys?

The fallback shortcuts **F18** (same as the Call key) and **Command+Shift+0** (same as the Mute key) work from any app whether the setting is on or off. The warning says so too: "F18 and Command+Shift+0 keep working either way."

## What each key does when it acts

**Call key** (default F4)
- Brings Grok Bot forward, launching it if needed. A window that is already visible is not raised. A hidden or minimized window is raised, and a missing window is reopened.
- Starts voice by clicking the center of **Start voice chat**. If that control is hidden or has no clickable frame, Hey Grok presses it through Accessibility. If the exact name is missing, Hey Grok looks for the same control by identifier or a close name, including a voice or mic button beside **Send**, and also checks Grok Bot's menu bar. If the click does not flip the call on within about 2 seconds, Hey Grok presses the control through Accessibility once. Hanging up uses the same click, with Accessibility press only as the fallback.
- Grok Bot shows **Start voice chat** only while the composer is empty. If the message bar already has typed text, the Call key still starts voice. Hey Grok does not clear, edit, or send that text. The log line `snapshot:` records whether typed text was seen and which control was chosen. Saying **"hey Grok"** with no call running uses the same lookup.
- Saying **"hey Grok"** with no call running starts voice the same way. See [Wake word](wake-word.md).
- A second press within 0.5 seconds is ignored.
- If **"Start voice when the Call key opens Grok"** is off and Grok Bot wasn't in front, the Call key only brings Grok Bot forward.

**Mute key** (default F5)
- Does nothing unless a Grok call is running. While the Mute key is the default F5, the Dictation key is swallowed even then, and Hey Grok logs that the mute key was ignored because no call is running, instead of opening Siri. Plain F5 still reaches the front app when there is no call.
- Mute, unmute, and Hang up are mouse clicks on the button center. Accessibility press is only the fallback if the button title does not change.
- Tap while muted: mic goes live. Tap while live: mic mutes.
- A tap mutes or unmutes and stays there. Hold about half a second or more while muted, with **Push-to-talk** on: talk while held, muted again on release. A tap while the mic is live mutes and stays muted.

## Typed text in the message bar

If you have already typed in Grok Bot's message bar, the Call key still starts a voice chat. Hey Grok does not clear the bar, edit the text, or press Send.

Grok Bot's own docs say **Start voice chat** shows only when the composer is empty. Once the bar has text, that waveform button is hidden and a **Send** button may appear. Hey Grok still looks for **Start voice chat**, including a hidden copy, a close name, a voice or microphone button beside Send, and Grok Bot's menu bar. If the control has no clickable frame, Hey Grok presses it through Accessibility. The typed text is left in the bar. The wake word uses the same lookup. `~/Library/Logs/GrokVoice.log` records a `snapshot:` line with whether typed text was seen and which control was chosen.

## Other details

- While F4 and F5 are the defaults, Hey Grok recognizes both kinds of press: the Spotlight (F4) and Dictation (F5) keys on Apple keyboards, and plain F4/F5 when "Use F1, F2, etc. keys as standard function keys" is turned on. With plain F4/F5, holding Fn, Command, Control, Option or Shift keeps the key normal.
- When an assigned key is captured, Hey Grok swallows it so Spotlight or Dictation doesn't also open.
- If **Call key** or **Mute key** is switched off in Settings, that key is passed through.

---

More guides: [Wake word](wake-word.md) · [Menu bar icon](menu-bar-icon.md) · [Permissions](permissions.md) · [Hotkey toggles](hotkey-toggles.md)
