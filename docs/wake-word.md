# Wake word: say "hey Grok"

<p align="center"><img src="../assets/grok-voice-logo-with-text.png" alt="Hey Grok logo" width="180"></p>

Say **"hey Grok"** to start a voice chat, or to unmute if you muted yourself on a call.

## The setting

**Settings > Voice > Say 'hey Grok'**

> Starts a voice chat when none is running, and unmutes a muted call. Pauses while the mic is live. On-device speech recognition.

It's **on by default**. The wake word is fixed as "hey Grok"; there's no custom phrase. Switch it off and Hey Grok stops listening.

## When it listens

Hey Grok listens when both of these are true:

1. **"Say 'hey Grok'"** is on.
2. Either no Grok voice call is running, or a call is running and Grok's mic is **muted**.

It pauses as soon as the mic goes live, so recognition doesn't sit on an open microphone, and it resumes when the mic is muted or the call ends. Switching the setting off stops it immediately.

## What happens when it hears you

- **No call running:** Hey Grok brings Grok Bot forward (launching it if needed) and starts voice. That is the same path the Call key uses, including when the message bar already has typed text. The Call key defaults to F4 and can be changed in Settings.
- **Call running and the mic muted:** Hey Grok clicks Grok Bot's **Unmute** button, the same click the Mute key uses. The menu bar icon turns green with **live**, and the mic flash overlay shows **LIVE**.
- It never mutes a live mic, and it never hangs up.
- If the mic went live in the meantime, it does nothing.
- A repeat within 1.5 seconds of the last match is ignored.

## How fast it fires

Speech recognition often hears "Hey" and "Grok" as two separate results, a fraction of a second apart, and may not glue them into one phrase for a second or more. Hey Grok remembers the recent words and fires as soon as "hey" has been followed by "grok" inside a short window. It does not wait for a combined or final transcript.

If you are farther from the Mac, the recognizer sometimes hears only "Grok". At **Normal** and **High**, that lone "grok" still counts when no other words were just heard, so a quiet "hey Grok" from across the room can start the chat. "Grok" inside a sentence does not.

## Wake word sensitivity

**Settings > Voice > Wake word sensitivity**, next to **Close after**.

| Choice | What it does |
|---|---|
| **Low** | Little or no boost. "hey" plus a clear "grok", close together. For a quiet room when you are near the Mac. |
| **Normal** (default) | Boosts quiet speech, leaves loud close speech alone, and keeps ignoring phrases like "a rock". This is the setting for a normal speaking voice from across a room. |
| **High** | Boosts further, and also accepts "grok" after any short word. Easier at a distance, and more likely to catch everyday speech. |

The choice is remembered. **Reset to defaults** puts it back to **Normal**. Hey Grok writes the active level to ~/Library/Logs/GrokVoice.log at startup and whenever you change it.

## It forgives how it sounds, within reason

Speech recognition doesn't always write "hey Grok" correctly. Hey Grok accepts close mishearings, such as "hey brock", "hey rock", "a grok", "hi grok" or "heygrok", and ignores punctuation and capitalization.

Loose pairs that show up in ordinary speech do **not** count. "a rock", "hi rock" and "ok rock" will not start or unmute a call. "hey rock" still will, because that is a common mishearing of "hey Grok".

## Private by design

- Recognition uses Apple's **on-device** speech recognizer (English, US). If on-device recognition isn't available, Hey Grok doesn't listen at all.
- The first time it needs to listen, macOS asks for **Microphone** and **Speech Recognition** permission. If either is denied, the wake word won't work until you allow it in System Settings > Privacy & Security.
- If you switch microphones or audio devices, the listener restarts on the new device by itself.

## Tips

- If "hey Grok" doesn't start a call, check that the setting is on and that Microphone and Speech Recognition are allowed.
- If it doesn't unmute, also check that a call is really muted (the menu bar shows red **muted**). While the menu bar shows green **live**, Hey Grok is not listening.
- Details of what was heard are written to ~/Library/Logs/GrokVoice.log, which helps if it isn't picking you up.

---

More guides: [Call key and Mute key behavior](f4-f5-behavior.md) · [Menu bar icon](menu-bar-icon.md) · [Permissions](permissions.md) · [Hotkey toggles](hotkey-toggles.md)
