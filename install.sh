#!/bin/sh
# Install or update the Fenced widget for the current user.
set -e
cd "$(dirname "$0")"
ID=io.github.bloxmine.kdefenced
if kpackagetool6 -t Plasma/Applet -l 2>/dev/null | grep -qx "$ID"; then
    kpackagetool6 -t Plasma/Applet -u .
    echo "Updated. Restart Plasma to load the new version:"
    echo "    systemctl --user restart plasma-plasmashell"
else
    kpackagetool6 -t Plasma/Applet -i .
    echo "Installed. Right-click the desktop → Add or Manage Widgets… → Fenced."
fi
