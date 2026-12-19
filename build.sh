#!/bin/bash
# Builds "Hey Grok.app" next to this script. Images are read from ./assets. Does not install, launch, or change Hammerspoon/Karabiner.
set -euo pipefail
cd "$(dirname "$0")"
APP="Hey Grok.app"
rm -rf "$APP" "Grok Key.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp assets/grok-logo-green.png assets/grok-logo-red.png "$APP/Contents/Resources/"
# App icon: rebuild GrokVoice.icns from the 1024 px PNG at every standard size.
rm -rf GrokVoice.iconset && mkdir GrokVoice.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s assets/grok-voice-icon-1024.png --out GrokVoice.iconset/icon_${s}x${s}.png >/dev/null
  d=$((s * 2))
  sips -z $d $d assets/grok-voice-icon-1024.png --out GrokVoice.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns GrokVoice.iconset -o GrokVoice.icns
cp GrokVoice.icns "$APP/Contents/Resources/GrokVoice.icns"
cp assets/grok-voice-icon-1024.png "$APP/Contents/Resources/AppIconSource.png"
cp assets/grok-voice-logo-with-text.png "$APP/Contents/Resources/LogoWithText.png"
cp Info.plist "$APP/Contents/Info.plist"
/usr/bin/swiftc -O -swift-version 5 \
  main.swift Log.swift SettingsStore.swift Hotkeys.swift GrokAccessibility.swift \
  VoiceSession.swift MicKey.swift WakeWord.swift AutoClose.swift Overlays.swift \
  SettingsUI.swift AppDelegate.swift TypedTextStart.swift \
  -o "$APP/Contents/MacOS/GrokVoice" \
  -framework AppKit -framework ApplicationServices -framework Carbon -framework Speech -framework AVFoundation
# Stable self-signed identity keeps the designated requirement (and Accessibility grant) across rebuilds.
SIGN_ID="Grok Voice Local Signing"
if ! security find-identity -v -p codesigning | grep -q "$SIGN_ID"; then echo "signing identity missing, using ad hoc"; SIGN_ID="-"; fi
codesign --force --sign "$SIGN_ID" --identifier com.dreyhicks.grokvoice "$APP"
codesign --verify --verbose=2 "$APP"
echo "built: $(pwd)/$APP"
