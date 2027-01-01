#!/data/data/com.termux/files/usr/bin/bash
# Debian Lite: Claude Code in Debian on an Android phone without root. Run inside Termux:
#   bash debian-lite.sh
# Safe to run again: it updates the commands and keeps the Debian system and your files.
# Copyright (C) 2026-2027 Henry Tryban. GNU General Public License, version 3.
LITE_VERSION=1.0
IMAGE=${LITE_IMAGE:-debian:trixie}     # Docker image to install
NAME=debian-lite                       # proot-distro container name
PACKAGES=${LITE_PACKAGES:-"curl ca-certificates git ripgrep procps nano less tzdata locales file unzip"}

say() { echo "- $*"; }
die() { echo "! $*" >&2; exit 1; }

# 0. Is this a Termux we can use?
case "$PREFIX" in */com.termux/files/usr) ;; *) die "run this inside the Termux app" ;; esac
[ "$(id -u)" != 0 ] || die "don't run this as root. On a rooted phone, use the Debian Chroot module instead"
[ -z "$PD_CONTAINER" ] || die "run this in Termux itself, not inside Debian"
case "$TERMUX_VERSION" in *play*) die "this is Termux from Google Play. Install it from F-Droid or GitHub instead" ;; esac
case "$(uname -m)" in aarch64|x86_64) ;; *) die "Claude Code needs a 64-bit phone (this one is $(uname -m))" ;; esac
FREE=$(df -Pk "$PREFIX" | awk 'NR==2{print int($4/1024)}')
[ "${FREE:-0}" -ge 2500 ] || die "needs about 2.5 GB free, only ${FREE} MB left"

# 1. Termux packages
say "Updating Termux packages"
export DEBIAN_FRONTEND=noninteractive
APT=(apt-get -y -q -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
pkg update -y </dev/null || die "could not reach the Termux package servers; run termux-change-repo and try again"
"${APT[@]}" full-upgrade </dev/null || die "Termux upgrade failed"
say "Installing proot-distro and adb"
"${APT[@]}" install proot-distro android-tools </dev/null || die "package install failed"
hash -r

# 2. Debian
ROOTFS=$PREFIX/var/lib/proot-distro/containers/$NAME/rootfs
if [ -x "$ROOTFS/bin/bash" ]; then
  say "Debian is already installed, keeping it"
else
  say "Installing Debian ($IMAGE)"
  proot-distro install --name "$NAME" "$IMAGE" || die "Debian install failed"
fi
indeb() { proot-distro login "$NAME" --env DEBIAN_FRONTEND=noninteractive -- /bin/bash -c "$1" </dev/null; }
say "Installing Debian packages (slow under proot, give it a few minutes)"
indeb "apt-get update -q && apt-get install -y -q $PACKAGES" || die "apt failed inside Debian"
if [ -x "$ROOTFS/root/.local/bin/claude" ] || [ -L "$ROOTFS/root/.local/bin/claude" ]; then
  say "Claude Code is already installed, keeping it"
else
  say "Installing Claude Code (native installer)"
  indeb "set -o pipefail; curl -fsSL https://claude.ai/install.sh | bash" || die "Claude Code install failed"
fi
grep -q '.local/bin' "$ROOTFS/root/.bashrc" 2>/dev/null ||
  echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$ROOTFS/root/.bashrc"

# 3. Commands. "android" is the same script in Termux and Debian.
say "Writing the deb, claude, android and phone-adb commands"
put() { rm -f "$1"; cat > "$1"; chmod 755 "$1"; }

put "$PREFIX/bin/deb" <<'EOT'
#!/data/data/com.termux/files/usr/bin/bash
# deb [command [args...]]: open a Debian shell, or run a command in it and stay in the shell.
[ -z "$PD_CONTAINER" ] || { echo "You are already inside Debian."; exit 1; }
termux-wake-lock >/dev/null 2>&1 &          # keep the CPU on while the screen is off
phone-adb start >/dev/null 2>&1 &           # reconnect adb if it was paired before
# The command travels as arguments, so its quoting survives.
exec proot-distro login debian-lite --env TZ="$(getprop persist.sys.timezone)" --env LANG=C.UTF-8 \
  -- /usr/local/bin/lite-shell "$@"
EOT

put "$PREFIX/bin/claude" <<'EOT'
#!/data/data/com.termux/files/usr/bin/bash
# claude [args...]: start Claude Code inside Debian.
exec deb claude "$@"
EOT

put "$ROOTFS/usr/local/bin/lite-shell" <<'EOT'
#!/bin/bash
export PATH="$HOME/.local/bin:$PATH"
cd "$HOME/phone" 2>/dev/null || cd
[ $# -gt 0 ] && "$@"
exec bash -l
EOT

put "$PREFIX/bin/phone-adb" <<'EOT'
#!/data/data/com.termux/files/usr/bin/bash
# phone-adb: connect this phone to itself over wireless debugging.
T=/data/data/com.termux/files
# Same adb key and server whether called from Termux or Debian.
export HOME=$T/home TMPDIR=$T/usr/tmp PATH=$T/usr/bin:$PATH
STATE=$HOME/.phone-adb

serial() { adb devices 2>/dev/null | awk '$1 ~ /^127\.0\.0\.1:/ && $2 == "device" {print $1; exit}'; }
try() {
  local tries="1 2 3 4"
  timeout 6 adb connect "127.0.0.1:$1" 2>&1 | grep -q '^connected\|^already' || tries=1
  for _ in $tries; do [ -n "$(serial)" ] && { echo "$1" > "$STATE"; return 0; }; sleep 0.3; done
  adb disconnect "127.0.0.1:$1" >/dev/null 2>&1; return 1
}
# Android picks a new port each time wireless debugging starts, so look for it on localhost.
ports() {
  python3 - <<'P'
import socket
for p in range(30000, 50000):
    s = socket.socket(); s.settimeout(0.2)
    if s.connect_ex(("127.0.0.1", p)) == 0: print(p)
    s.close()
P
}
connect() {
  [ -n "$(serial)" ] && return 0
  [ -e "$STATE" ] || return 1               # never paired
  local p
  for p in $(cat "$STATE") $(ports); do try "$p" && return 0; done
  return 1
}
pair() {
  cat <<'M'
1. Open Settings > System > Developer options > Wireless debugging and turn it on.
   (No Developer options? Settings > About phone, tap Build number 7 times.)
2. Put Settings and Termux in split screen: the code disappears if you leave that screen.
3. Tap "Pair device with pairing code".
M
  local port=$1 code=$2
  [ -n "$port" ] || read -r -p "Port shown in that box (after the colon): " port
  [ -n "$code" ] || read -r -p "Pairing code: " code
  case "$port$code" in ''|*[!0-9]*) echo "! The port and code are numbers only."; return 1 ;; esac
  adb pair "127.0.0.1:$port" "$code" | tee "$TMPDIR/phone-adb.out"
  grep -q 'Successfully paired' "$TMPDIR/phone-adb.out" || { echo "! Pairing failed. Get a new code and try again."; return 1; }
  touch "$STATE"
  sleep 1
  connect && { echo "Connected. Try: android \"getprop ro.product.model\""; return 0; }
  echo "! Paired, but could not connect. Check that Wireless debugging is still on, then run: phone-adb"
  return 1
}
off_help() { echo "! Not connected. Turn on Wireless debugging (Developer options) and run: phone-adb" >&2; }

case "$1" in
  '')
    if connect; then echo "Connected ($(serial))."
    elif [ -e "$STATE" ]; then off_help; echo "  If it is on, pair again with: phone-adb pair" >&2; exit 1
    else pair; fi ;;
  pair) pair "$2" "$3" ;;
  start) connect ;;
  serial) connect && serial ;;
  status) s=$(serial); [ -n "$s" ] && echo "Connected ($s)." || { echo "Not connected."; exit 1; } ;;
  keep-alive)
    connect || { off_help; exit 1; }
    if [ "$2" = off ]; then
      adb -s "$(serial)" shell "settings delete global settings_enable_monitor_phantom_procs; cmd deviceidle whitelist -com.termux" </dev/null
    else
      # Stop Android killing Termux's child processes (Android 12L+) and exempt it from battery optimization.
      adb -s "$(serial)" shell "settings put global settings_enable_monitor_phantom_procs false; cmd deviceidle whitelist +com.termux" </dev/null
    fi ;;
  forget) adb disconnect >/dev/null 2>&1; rm -f "$STATE"; echo "Forgotten. Also remove it under Wireless debugging > Paired devices." ;;
  *) echo "usage: phone-adb [pair [PORT CODE] | status | keep-alive [off] | forget]"; exit 2 ;;
esac
EOT

put "$PREFIX/bin/android" <<'EOT'
#!/data/data/com.termux/files/usr/bin/bash
# android "<cmd>": run a command in Android's own shell, as the "shell" user (not root), through adb.
T=/data/data/com.termux/files
export HOME=$T/home TMPDIR=$T/usr/tmp PATH=$T/usr/bin:$PATH
s=$(phone-adb serial) || {
  echo "android: not connected. Turn on Wireless debugging, then run in Termux: phone-adb" >&2; exit 255; }
exec adb -s "$s" shell "$*"
EOT
for c in android phone-adb; do
  printf '#!/bin/sh\nexec /data/data/com.termux/files/usr/bin/bash /data/data/com.termux/files/usr/bin/%s "$@"\n' $c |
    put "$ROOTFS/usr/local/bin/$c"
done

# 4. Project folder
mkdir -p "$ROOTFS/root/phone"
if [ ! -e "$ROOTFS/root/phone/CLAUDE.md" ]; then
  cat > "$ROOTFS/root/phone/CLAUDE.md" <<'EOT'
You are running in Debian under proot, inside the Termux app, on the Android phone you are working with.
There is no root. `id` says root here, but that is proot pretending; real mounts, services and raw devices don't work.
Run Android commands via `android "<cmd>"` (e.g. android "pm list packages"). They run as Android's `shell` user over wireless debugging: enough for pm, am, settings, dumpsys, logcat, input and screencap, but not other apps' private data or system files.
If `android` says it is not connected, ask the user to turn on Wireless debugging, then run `phone-adb`. Don't look for another way in.
Commands that start many processes or touch many files are slow here.
Rebooting, turning off Wi-Fi, or stopping Termux ends this session or the adb connection; warn first and save notes to ~/phone/NOTES.md.
Ask before uninstalling apps, clearing app data or changing system settings.
Internal storage is at /sdcard once the user has run termux-setup-storage in Termux.
EOT
fi

echo
say "Done (Debian Lite $LITE_VERSION)."
echo "  claude      start Claude Code and sign in"
echo "  deb         open a Debian shell"
echo "  phone-adb   let Claude run Android commands (optional, one-time pairing)"
