#!/bin/sh
# Removes the Palmtop VNC helper from this Mac.
LABEL=com.hawayoo.palmtop
SYS="/Library/Application Support/Palmtop"; SPL="/Library/LaunchAgents/$LABEL.plist"
if [ -e "$SPL" ] || [ -d "$SYS" ]; then
  # installed for all accounts: taking it out needs an administrator
  echo "Installed for all accounts: an administrator password is needed."
  for u in $(ps -axo uid=,comm= | awk '/loginwindow.app/ && $1 != 0 {print $1}' | sort -u); do sudo launchctl bootout "gui/$u/$LABEL" 2>/dev/null; done
  sudo rm -f "$SPL" || exit 1
  sudo rm -rf "$SYS"
fi
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
pkill -U "$(id -u)" -f "palmtopd display" 2>/dev/null
pkill -U "$(id -u)" -f "helper.pl" 2>/dev/null
rm -rf "$HOME/.palmtop"
echo "Palmtop VNC helper removed."
