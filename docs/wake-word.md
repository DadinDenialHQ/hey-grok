# Wake word: say "hey Grok" to unmute

<p align="center"><img src="../assets/grok-voice-logo-with-text.png" alt="Hey Grok logo" width="180"></p>

Muted yourself on a Grok voice call and want back in without touching the keyboard? Just say **"hey Grok"**.

## The setting

**Settings > Voice > Say 'hey Grok' to unmute**

> While a call is muted, say the wake word to go live. Uses on-device speech recognition.

It's **on by default**. The wake word is fixed as "hey Grok"; there's no custom phrase.

## When it listens

Hey Grok listens **only** when all three are true:

1. **"Say 'hey Grok' to unmute"** is on.
2. A Grok voice call is running (Grok Bot shows its **Hang up** button).
3. Grok's mic is **muted**.

It stops listening as soon as the mic goes live, the call ends, or you switch the setting off. So outside a muted call, Hey Grok isn't using the microphone at all.

## What happens when it hears you

- If a call is running and Grok's mic is muted, Hey Grok presses Grok Bot's **Unmute** button. The menu bar icon turns green with **live**, and the mic flash overlay shows **LIVE**.
- It **only unmutes**. It never mutes a live mic, and it never starts or hangs up a call.
- If the call ended or the mic went live in the meantime, it does nothing.
- A repeat within 1.5 seconds of the last match is ignored.

## It forgives how it sounds

Speech recognition doesn't always write "hey Grok" correctly. Hey Grok accepts common mishearings, such as "hey brock", "hey rock", "a grok", "hi grok" or "heygrok", and ignores punctuation and capitalization.

## Private by design

- Recognition uses Apple's **on-device** speech recognizer (English, US). If on-device recognition isn't available, Hey Grok doesn't listen at all.
- The first time it needs to listen, macOS asks for **Microphone** and **Speech Recognition** permission. If either is denied, the wake word won't work until you allow it in System Settings > Privacy & Security.
- If you switch microphones or audio devices, the listener restarts on the new device by itself.

## Tips

- If "hey Grok" doesn't unmute, check that the setting is on, that a call is really muted (the menu bar shows red **muted**), and that Microphone and Speech Recognition are allowed.
- Details of what was heard are written to ~/Library/Logs/GrokVoice.log, which helps if it isn't picking you up.

---

More guides: [F4 & F5 behavior](f4-f5-behavior.md) · [Menu bar icon](menu-bar-icon.md) · [Permissions](permissions.md) · [Hotkey toggles](hotkey-toggles.md)
