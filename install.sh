#!/bin/sh
# Palmtop VNC helper for the Mac: phone-shaped screen, rotation, and typing in Korean/Japanese/Chinese.
#   curl -fsSL https://raw.githubusercontent.com/rsody/palmtop-helper/main/install.sh | sh
# It installs into ~/.palmtop for the current user only (no administrator password), and starts
# at login. Remove it with:  sh ~/.palmtop/uninstall.sh
set -e
VER=1.1.4
SUM=44f450a8f19b00ba69cbab4add3af572b5d097bbe74d02616b0668cdb9cf72c4
BASE=https://github.com/rsody/palmtop-helper/releases/download/v$VER
DIR="$HOME/.palmtop"; LABEL=com.hawayoo.palmtop; PL="$HOME/Library/LaunchAgents/$LABEL.plist"
case "$(defaults read -g AppleLocale 2>/dev/null)" in ko*) KO=1;; *) KO=0;; esac
say() { if [ $KO = 1 ]; then echo "$2"; else echo "$1"; fi; }
[ "$(uname)" = Darwin ] || { say "This installer is for macOS." "맥에서만 설치할 수 있습니다."; exit 1; }
major=$(sw_vers -productVersion | cut -d. -f1)
[ "$major" -ge 13 ] || { say "macOS 13 or later is needed." "macOS 13 이상이 필요합니다."; exit 1; }
[ "$(id -u)" != 0 ] || { say "Run it as yourself, without sudo." "sudo 없이 본인 계정으로 실행해 주세요."; exit 1; }

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
say "Downloading the helper $VER ..." "도우미 $VER 내려받는 중 ..."
curl -fsSL "$BASE/palmtop-helper-$VER.tar.gz" -o "$tmp/h.tgz"
[ "$(shasum -a 256 "$tmp/h.tgz" | cut -d' ' -f1)" = "$SUM" ] || { say "The download does not match. Nothing was installed." "내려받은 파일이 원본과 다릅니다. 설치하지 않았습니다."; exit 1; }

uid=$(id -u)
if launchctl print "gui/$uid/$LABEL" >/dev/null 2>&1; then
  launchctl bootout "gui/$uid/$LABEL" 2>/dev/null || true
  # stopping takes a moment; starting again before it is done fails
  i=0; while launchctl print "gui/$uid/$LABEL" >/dev/null 2>&1 && [ $i -lt 20 ]; do sleep 0.5; i=$((i + 1)); done
fi
mkdir -p "$DIR" "$HOME/Library/LaunchAgents"
tar -xzf "$tmp/h.tgz" -C "$DIR"
chmod 755 "$DIR/palmtopd" "$DIR/watch.sh" "$DIR/hidpi.sh" "$DIR/helper.pl" "$DIR/uninstall.sh"
echo "$VER" > "$DIR/version"
cat > "$PL" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$LABEL</string>
<key>ProgramArguments</key><array><string>/bin/sh</string><string>$DIR/watch.sh</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><true/>
<key>LimitLoadToSessionType</key><string>Aqua</string>
<key>StandardErrorPath</key><string>$DIR/watch.log</string>
</dict></plist>
PLIST
ok=0
for i in 1 2 3 4 5; do
  launchctl bootstrap "gui/$uid" "$PL" 2>/dev/null && { ok=1; break; }
  launchctl print "gui/$uid/$LABEL" >/dev/null 2>&1 && { ok=1; break; }
  sleep 1
done
if [ $ok != 1 ]; then
  say "Installed, but the helper could not be started now. It starts at the next login." "설치는 됐지만 지금 바로 켜지 못했습니다. 다음 로그인 때 켜집니다."
  exit 1
fi

say "Installed. The helper is running and will start at login." "설치했습니다. 도우미가 실행 중이고, 로그인할 때마다 자동으로 켜집니다."
if ! netstat -an -p tcp | grep '[.]5900 ' | grep -q LISTEN; then
  say "Screen Sharing is off. Turn it on: System Settings > General > Sharing > Screen Sharing." "화면 공유가 꺼져 있습니다. 시스템 설정 > 일반 > 공유 > 화면 공유를 켜 주세요."
fi
say "To remove:  sh ~/.palmtop/uninstall.sh" "지우려면:  sh ~/.palmtop/uninstall.sh"
