#!/bin/sh
# hidpi.sh W H : put the new screen shape into its 2x mode (macOS may open it at 1x: tiny text).
DIR="$HOME/.palmtop"
# A size macOS refused is not tried again for ten minutes, so turning the phone stays quick.
MARK="$DIR/nohidpi-$1x$2"
[ -n "$(find "$MARK" -mmin -10 2>/dev/null)" ] && exit 1
for i in 1 2 3 4 5 6 7 8; do
  sleep 1
  # the display can go away meanwhile (lid opened, phone turned): that says nothing about the size
  pgrep -U "$(id -u)" -f "palmtopd display $1 $2\$" >/dev/null || exit 1
  "$(dirname "$0")/palmtopd" setmode "$1" "$2" && exit 0
done
# Only a refusal with somebody connected says the size is unusable; with no viewer the screen
# sleeps and every size is refused.
netstat -an -p tcp | grep "[.]5900 " | grep -q ESTABLISHED && touch "$MARK"
echo "$(date '+%H:%M:%S') could not set $1x$2 to 2x"
exit 1
