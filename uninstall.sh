#!/bin/sh
# Removes the Palmtop VNC helper from this Mac.
LABEL=com.hawayoo.palmtop
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
pkill -f "$HOME/.palmtop/palmtopd display" 2>/dev/null
pkill -f "$HOME/.palmtop/helper.pl" 2>/dev/null
rm -rf "$HOME/.palmtop"
echo "Palmtop VNC helper removed."
