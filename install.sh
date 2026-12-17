#!/bin/sh
# Installs Hey Grok into Applications, clears the download warning, and opens Accessibility settings.
set -e
cd "$(dirname "$0")"
rm -rf "/Applications/Hey Grok.app" && ditto "Hey Grok.app" "/Applications/Hey Grok.app" && xattr -dr com.apple.quarantine "/Applications/Hey Grok.app" && open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility" && echo "Hey Grok installed. Turn on Hey Grok under Accessibility, then open it from Applications."
