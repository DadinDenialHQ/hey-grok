# Permissions: what Hey Grok asks for, and why

Hey Grok asks for as little as it can. Here's each permission, what it's for, and what happens without it.

## Accessibility (required)

Hey Grok uses Accessibility to:

- find and press Grok Bot's **Start voice chat**, **Hang up**, **Mute** and **Unmute** controls. When the message bar already has text, Hey Grok sets that text aside, presses **Start voice chat**, then puts the text back;
- bring Grok Bot's minimized windows back, or minimize them when **Minimize Grok after hanging up** is on;
- read whether a call is running and whether the mic is muted, which drives the menu bar icon and the wake word.

When Hey Grok first opens, macOS asks for Accessibility. To change it later, go to **System Settings > Privacy & Security > Accessibility**.

If it's missing:
- Settings shows **Accessibility needed** in the top-right corner.
- The menu bar menu shows **Accessibility not granted**. Choose it to jump to the Accessibility settings.

## Microphone and Speech Recognition (wake word only)

The wake word uses Apple's on-device speech recognition, which needs both **Microphone** and **Speech Recognition** access. Hey Grok asks for them only when the wake word is on and starts listening. That is whenever no call is running, and again while a call is muted. It does not listen while the mic is live. If you deny them, everything else keeps working; only "hey Grok" won't start or unmute a call.

Change them in **System Settings > Privacy & Security > Microphone** and **Speech Recognition**.

The wake word requires on-device recognition. If it isn't supported on your Mac, Hey Grok doesn't listen, and audio isn't sent anywhere instead.

## Input Monitoring (usually not needed)

Hey Grok watches for the Call key and Mute key with a system event tap. The defaults are F4 and F5, and either key can be changed in Settings. If macOS won't create that tap and Input Monitoring isn't granted, Hey Grok asks for Input Monitoring and tries again a few seconds later. The F18 and Command+Shift+0 fallback shortcuts use normal macOS hotkey registration and don't need it.

## Opening the app the first time

Hey Grok isn't signed with an Apple Developer ID or notarized. On first open, macOS may say it can't check the app. Right-click **Hey Grok.app** and choose **Open**, or allow it in **System Settings > Privacy & Security**.

build.sh signs the app with a local self-signed identity named "Grok Voice Local Signing" if one exists in your keychain, so the Accessibility permission survives rebuilds. Otherwise it signs ad hoc.

## Open at login

**Settings > General > Open at login** is on by default, so Hey Grok starts when you log in. It adds Hey Grok to your Login Items. Turn it off there if you don't want that.

## Privacy notes

- Speech for the wake word is processed on your Mac only.
- Hey Grok writes a log to ~/Library/Logs/GrokVoice.log, including what the wake word listener heard. It stays on your Mac.

---

More guides: [Wake word](wake-word.md) · [Call key and Mute key behavior](f4-f5-behavior.md) · [Menu bar icon](menu-bar-icon.md) · [Hotkey toggles](hotkey-toggles.md)
