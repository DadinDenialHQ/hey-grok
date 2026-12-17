# Hey Grok for Mac

The same instructions are in **Hey Grok - Install Guide.pdf**, included in this download.

## What it is

Say "Hey Grok" and Grok Bot's voice chat starts, with no clicking. Hey Grok runs quietly in the menu bar at the top of your screen, and it's free.

It listens for the words "Hey Grok". When it hears them, it brings Grok Bot to the front and starts voice chat with the same keys you'd press yourself: Command+L, Tab, Tab, Tab, Space.

## What you need

- A Mac with Apple silicon (M1 or newer).
- macOS 14.4 or later.
- The Grok Bot app, installed and signed in.

## 1. Install

1. Double-click **Hey-Grok-mac.zip** to unzip it. A folder called **Hey-Grok-mac** appears.
2. Open that folder and drag **Hey Grok** into your **Applications** folder.

Or, if you prefer, open Terminal in that folder and run `sh install.sh`. It puts Hey Grok in Applications for you.

## 2. Open it the first time

macOS may warn that Hey Grok is from an unidentified developer. That's normal for a free app like this.

1. Click **Done** (not "Move to Trash").
2. Open **System Settings**, then **Privacy & Security**, and scroll down.
3. Next to the message about Hey Grok, click **Open Anyway**. Confirm with **Open Anyway** again, and enter your password if asked.

You can also right-click (Control-click) Hey Grok in Applications and choose **Open**, or run:

    xattr -dr com.apple.quarantine "/Applications/Hey Grok.app"

## 3. Give it permission

1. **Microphone:** when macOS asks, click **Allow**.
2. **Accessibility:** open **System Settings**, then **Privacy & Security**, then **Accessibility**. Turn on the switch next to **Hey Grok**. If you don't see it, click **+**, open **Applications**, choose **Hey Grok**, and click Open. This is the step people most often get stuck on. Without it, Hey Grok hears you but can't start voice chat.
3. **Quit and reopen Hey Grok** so it picks up the new permission. To quit, click its icon in the menu bar and choose **Quit Hey Grok**, then open it again from Applications.
4. If macOS asks whether Hey Grok may **control Grok Bot**, click **OK**.

## Using it

- Keep **Grok Bot open**, with its message box **empty** and voice chat **off**.
- Say **"Hey Grok"**. Voice chat starts.
- If Grok Bot's voice chat is already on, Hey Grok skips it, so it won't interrupt a call.
- After it hears you, it ignores "Hey Grok" for 10 seconds so it doesn't start twice.

## Start it when you log in (optional)

Open **System Settings**, then **General**, then **Login Items**. Under "Open at Login", click **+** and choose **Hey Grok** from Applications.

## If something goes wrong

- **It hears you, but nothing happens.** The Accessibility permission may not have stuck. In **System Settings > Privacy & Security > Accessibility**, select **Hey Grok** and click **−** to remove it. Then click **+**, add **Hey Grok** from Applications again, and make sure it's switched on. Quit and reopen Hey Grok.
- **Nothing happens at all.** Make sure Grok Bot is open, its message box is empty, and voice chat is off.
- **It fires when you didn't say it, or it doesn't hear you.** How sensitive it is is set inside the app and can't be changed from the menu.
- **Quitting Hey Grok.** Click its menu bar icon and choose **Quit Hey Grok**. On Macs with a notch, the icon can be hidden if the menu bar is crowded. In that case, open **Activity Monitor** (in Applications, then Utilities), search for **Hey Grok**, select it, and click the stop button.
- **Checking the log.** Hey Grok keeps a record in `~/Library/Logs/HeyGrok.log`. In Finder, choose **Go > Go to Folder…**, paste that path, and press Return.
- **Don't run two copies.** If you also run the Hey Grok script in Terminal, quit one of them.

## Uninstall

1. Quit Hey Grok.
2. If you added it to Login Items, remove it there (System Settings > General > Login Items, select Hey Grok, click −).
3. Drag **Hey Grok** from Applications to the Trash.
4. Optionally, remove it from the Accessibility list (select it, click −).
5. Optionally, delete its leftover files: `~/Library/Application Support/Hey Grok` and `~/Library/Logs/HeyGrok.log`.

## Good to know

- The wake word inside the app is a personal "Hey Grok" model. It works best for voices similar to the one it was trained on.

Hey Grok is an unofficial, fan-made tool. It is not affiliated with, endorsed by, or made by xAI or Grok.

## Download

Grab **Hey-Grok-mac.zip** from the [latest release](https://github.com/dreymhicks-boop/hey-grok/releases/latest), unzip it, and follow the install guide PDF inside.
