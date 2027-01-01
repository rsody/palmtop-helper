#!/bin/sh
# Palmtop VNC helper: keeps a phone-shaped virtual display for the app.
# The app asks for a shape through helper.pl, which writes "orient long short" (points) to the
# geom file. A change restarts the display in the new shape, but only while a viewer is
# connected (changing it with nobody connected leaves a dead screen).
#   lid closed (MacBook shut, on power): the display is always there.
#   otherwise (lid open, or a desktop Mac): the display exists only while the app is connected,
#     and the Mac's own screens mirror it for that time. The file ~/.palmtop/nomirror turns this
#     off: the app then gets the Mac's regular screen.
#   lid just opened: somebody is at the MacBook, so its own screen comes back at once and is left
#     alone until the app has been gone for a while (palmtopd also ends itself on that event).
# The state file tells the app what is on screen now.
LONG=1170; SHORT=540      # used until the app asks for something else; pixels are 2x
# Programs sit next to this script; what is kept per account (state, logs, the asked shape) is in
# ~/.palmtop. Installed for one account the two are the same folder. Installed for all accounts
# (under /Library) a copy of this script runs in every logged-in account, and only the copy of the
# account that has the screen works: a display made from a background account never comes up.
PROG=$(cd "$(dirname "$0")" && pwd); DIR="$HOME/.palmtop"; BIN="$PROG/palmtopd"; ME=$(id -un); MYID=$(id -u)
mkdir -p "$DIR"
case "$PROG" in /Library/*) ALL=1;; *) ALL=0;; esac
viewer() { netstat -an -p tcp | grep '[.]5900 ' | grep -q ESTABLISHED; }
appseen() { [ -n "$(find "$DIR/seen" -mtime -15s 2>/dev/null)" ]; }   # helper.pl touches it on every request
lidnow() { ioreg -r -k AppleClamshellState -d 4 | grep -q '"AppleClamshellState" = Yes' && echo closed || echo open; }
hidpi() { /bin/sh "$PROG/hidpi.sh" "$1" "$2"; }
trim() { [ -f "$1" ] && [ "$(wc -c < "$1")" -gt 1000000 ] && tail -c 200000 "$1" > "$1.tmp" && mv "$1.tmp" "$1"; }
num() { case "$1" in ''|*[!0-9]*) echo "$2";; *) if [ "$1" -ge "$3" ] && [ "$1" -le "$4" ]; then echo "$1"; else echo "$2"; fi;; esac; }
readgeom() {
  set -- $(cat "$DIR/geom" 2>/dev/null)
  o=$1; [ "$o" = portrait ] || o=landscape
  l=$(num "$2" $LONG 600 2400); s=$(num "$3" $SHORT 360 900)
  want="$o $l $s"
  if [ $o = portrait ]; then W=$s; H=$l; else W=$l; H=$s; fi
}
last=""
state() {
  new="orient=$1 w=$2 h=$3 lid=$4 ready=$5"
  [ "$new" = "$last" ] && return
  echo "$new" > "$DIR/state.tmp" && mv "$DIR/state.tmp" "$DIR/state"; last=$new
}
[ -f "$DIR/geom" ] || echo "landscape $LONG $SHORT" > "$DIR/geom"
pid=""; cur=""; lid=""; n=0; CO=landscape; CW=0; CH=0; hok=0; idle=99; hold=0; quiet=0
# A display left running by an earlier copy of this script is kept as it is, so restarting the
# script does not blank the screen.
pkill -U "$MYID" -f "$PROG/helper.pl" 2>/dev/null
old=$(pgrep -U "$MYID" -f "$BIN display [0-9]" | head -1)
if [ -n "$old" ]; then
  set -- $(ps -o args= -p "$old")
  pid=$old; CW=$3; CH=$4
  if [ "$CW" -lt "$CH" ]; then CO=portrait; cur="portrait $CH $CW"; else CO=landscape; cur="landscape $CW $CH"; fi
fi
lpid=""; cpid=""; away=0
listen() { /usr/bin/perl "$PROG/helper.pl" >> "$DIR/helper.log" 2>&1 & lpid=$!; }
[ $ALL = 1 ] || listen
trap 'kill $lpid $pid $cpid 2>/dev/null; exit 0' TERM INT
while :; do
  was=$lid; lid=$(lidnow)
  if [ "$was" = closed ] && [ $lid = open ]; then hold=1; quiet=0; fi
  if [ $((n % 5)) -eq 0 ]; then
    con=$(stat -f%Su /dev/console 2>/dev/null)
    # Another account has the screen. Installed for everyone: its copy of this script serves the app. Installed per
    # account: let go only if that account runs its own helper, which needs the port this one holds.
    away=0
    if [ -n "$con" ] && [ "$con" != root ] && [ "$con" != "$ME" ]; then
      if [ $ALL = 1 ] || pgrep -u "$con" -f '/\.palmtop/watch\.sh' >/dev/null 2>&1; then away=1; fi
    fi
    [ $away = 1 ] || kill -0 "$lpid" 2>/dev/null || listen
  fi
  if [ $away = 1 ]; then
    # another account has the screen: its own copy serves the app, this one lets go of everything
    [ -n "$pid" ] && { kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; pid=""; cur=""; }
    [ -n "$lpid" ] && { kill "$lpid" 2>/dev/null; lpid=""; }
    [ -n "$cpid" ] && { kill "$cpid" 2>/dev/null; cpid=""; }
    state $CO 0 0 away 0; n=$((n + 1)); sleep 1; continue
  fi
  [ $((n % 600)) -eq 0 ] && { trim "$DIR/run.log"; trim "$DIR/helper.log"; trim "$DIR/client.log"; }
  n=$((n + 1))
  readgeom
  # A sleeping display draws nothing, and with the lid closed it falls asleep again within seconds:
  # hold it awake for as long as the app is talking to us or somebody is watching.
  if viewer || appseen; then kill -0 "$cpid" 2>/dev/null || { /usr/bin/caffeinate -d -u -t 7200 & cpid=$!; }
  elif [ -n "$cpid" ]; then kill "$cpid" 2>/dev/null; cpid=""; fi
  if [ $hold = 1 ]; then
    if viewer || appseen; then quiet=0; else quiet=$((quiet + 1)); fi
    [ $quiet -ge 20 ] && hold=0
  fi
  if [ $lid = closed ]; then need=1; word=closed; idle=99; hold=0
  elif [ $hold = 1 ]; then need=0; word=open; idle=99
  elif [ -f "$DIR/nomirror" ]; then need=0; word=open
  else
    # Kept for a few seconds after the viewer goes: the app reconnects when the shape changes.
    word=mirror
    if viewer && appseen; then idle=0; else idle=$((idle + 1)); fi
    if [ $idle -eq 0 ] || { [ -n "$pid" ] && [ $idle -lt 8 ]; }; then need=1; else need=0; fi
  fi
  if [ $need = 1 ]; then
    if [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null || { [ "$want" != "$cur" ] && viewer; }; then
      state $o $W $H $word 0
      [ -n "$pid" ] && kill "$pid" 2>/dev/null && wait "$pid" 2>/dev/null
      "$BIN" display $W $H >> "$DIR/run.log" 2>&1 &
      pid=$!; cur=$want; CO=$o; CW=$W; CH=$H
      # with nobody connected the screen sleeps and the mode change is always refused (slowly); leave it to the check below
      hok=0; if viewer; then hidpi $W $H >> "$DIR/run.log" 2>&1 && hok=1; fi
    fi
    # macOS drops back to the 1x mode when the screen sleeps (viewer gone), so the mode is checked
    # again while somebody is connected, not only right after the display is made.
    if viewer && { [ "$hok" != 1 ] || [ $((n % 3)) -eq 0 ]; }; then
      out=$(hidpi $CW $CH 2>&1) && hok=1 || hok=0
      echo "$out" | grep -v " already " | grep . >> "$DIR/run.log"
    fi
    state $CO $CW $CH $word 1
  else
    [ -n "$pid" ] && { kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; pid=""; cur=""; }
    state $CO 0 0 $word 0
  fi
  sleep 1
done
