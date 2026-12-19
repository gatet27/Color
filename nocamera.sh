#!/bin/sh
# nocamera: your MacBook sees the color of what you hold up to it, through the screen, with the camera off.
#
#   curl -fsSL a90.com/nocamera | sh     downloads the latest release (signed and notarized by Apple) to a
#                                        temporary folder, runs it, and deletes the folder when you quit
#   sh nocamera.sh                       from a clone or the unzipped source: builds the nocamera.swift beside
#                                        it into ./nocamera (once) and runs it; downloads nothing
#
# It installs nothing and needs no password. Building from source needs Apple's command line tools, and it says
# how to get them if they're missing. Set NOCAMERA_BUILD=1 to build from source when piped from curl too.
#
# Everything is inside main(), which runs on the last line, so a download cut off partway runs nothing.
set -e
REL_URL=https://github.com/os6/nocamera/releases/latest/download/nocamera.zip
SRC_URL=https://raw.githubusercontent.com/os6/nocamera/main/nocamera.swift
TTY=""; [ -t 1 ] && TTY=1
if [ -n "$TTY" ]; then B=$(printf '\033[1m'); D=$(printf '\033[2m'); R=$(printf '\033[0m'); else B=; D=; R=; fi
say() { echo "  $1 ${B}$2${R}"; shift 2; for l in "$@"; do echo "    ${D}$l${R}"; done; echo; }
ROWS=""
stop() { if [ -n "$ROWS" ]; then echo; fi; say "$@"; exit 1; }
ok() { echo "  ✓ $1${2:+  ${D}$2${R}}"; ROWS=1; if [ -n "$TTY" ]; then sleep 0.07; fi; }   # a short beat between rows
# on the way out, however it ends: stop the download and the build if they're still going, delete the temporary
# folder, and show the cursor again
dir=""; dl=""; pid=""
cleanup() {
  if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || true; fi
  if [ -n "$dl" ]; then kill "$dl" 2>/dev/null || true; fi
  if [ -n "$dir" ]; then rm -rf "$dir"; fi
  if [ -n "$TTY" ]; then printf '\033[?25h'; fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

main() {

echo
echo "  ${B}nocamera${R}"
echo "  ${D}your MacBook sees color through its screen${R}"
echo "  ${D}a90.com · x.com/codycollier${R}"
echo

# What to run: the source beside this script (a clone or the unzipped source), or else the signed release,
# downloaded in the background while the checks run. Without a release to download, it builds from source.
here=""; rel=""
if [ -f "$0" ] && [ -f "$(dirname "$0")/nocamera.swift" ]; then here=$(cd "$(dirname "$0")" && pwd); fi
if [ -n "$here" ]; then
  src="$here/nocamera.swift"; bin="$here/nocamera"; log="$here/.build.log"
else
  dir=$(mktemp -d)
  src="$dir/nocamera.swift"; bin="$dir/nocamera"; log="$dir/build.log"
  if [ "$(uname -s)" = "Darwin" ]; then
    if [ -z "$NOCAMERA_BUILD" ]; then rel=1; curl -fsSL "$REL_URL" -o "$dir/nocamera.zip" 2>/dev/null & dl=$!
    else curl -fsSL "$SRC_URL" -o "$src" 2>/dev/null & dl=$!; fi
  fi
fi

# 1. a Mac on macOS 12 or later, a MacBook (every MacBook has an internal battery), and one whose sensor sees color
[ "$(uname -s)" = "Darwin" ] || stop "✕" "This isn't a Mac" "nocamera reads the light sensor next to a MacBook's camera."
if [ -n "$SSH_CONNECTION" ] || [ -n "$SSH_TTY" ]; then
  stop "✕" "Run it on the MacBook itself" "It opens on the MacBook's own screen, so it can't run over SSH." \
    "Open Terminal on the MacBook and run it there."
fi
major=$(sw_vers -productVersion 2>/dev/null | cut -d. -f1)
if [ -n "$major" ] && [ "$major" -lt 12 ] 2>/dev/null; then
  stop "✕" "nocamera needs macOS 12 or later" "This Mac has macOS $(sw_vers -productVersion)."
fi
if command -v pmset >/dev/null 2>&1 && ! pmset -g batt 2>/dev/null | grep -q InternalBattery; then
  stop "✕" "nocamera needs a MacBook" "It reads the light sensor next to the camera, which desktop Macs don't have." \
    "It works on MacBooks with True Tone: MacBook Pro from 2018 on, MacBook Air from 2019 on."
fi
# True Tone: MacBook Pro from 2018 (MacBookPro15), MacBook Air from 2019 (MacBookAir8,2), every Apple silicon MacBook
# (MacBookPro17, MacBookAir10 and the later "Mac" names). Unknown names pass; nocamera checks the sensor itself too.
model=$(sysctl -n hw.model 2>/dev/null || true)
case "$model" in
  MacBookPro[0-9],*|MacBookPro1[0-4],*|MacBookAir[0-7],*|MacBookAir8,1|MacBook[0-9]*,*)
    stop "✕" "This MacBook's light sensor can't see color" \
      "nocamera needs True Tone: MacBook Pro from 2018 on, MacBook Air from 2019 on." "This one is a $model." ;;
esac
chip=$(sysctl -n machdep.cpu.brand_string 2>/dev/null | sed 's/(R)//g; s/(TM)//g; s/ CPU.*//' || true)
ok "MacBook with True Tone" "$chip"

# 2. the release: unzipped, and run only if its signature checks out
if [ -n "$rel" ]; then
  got=0; wait "$dl" 2>/dev/null || got=$?
  dl=""
  if [ "$got" -eq 0 ] && [ -s "$dir/nocamera.zip" ] && ditto -x -k "$dir/nocamera.zip" "$dir" 2>/dev/null && [ -f "$bin" ]; then
    codesign --verify --strict -R="notarized" --check-notarization "$bin" 2>/dev/null || stop "✕" "The download didn't pass its signature check" \
      "It wasn't run. Please try again, or open an issue at github.com/os6/nocamera"
    ok "Downloaded" "$(awk -v b="$(wc -c < "$bin")" 'BEGIN { printf "%.1f MB", b / 1048576 }'), signed and notarized by Apple"
    echo
    "$bin"
    exit 0
  fi
  # no release to download: build from source instead (and if that can't be downloaded either, it's the connection)
  rm -f "$dir/nocamera.zip"
  curl -fsSL "$SRC_URL" -o "$src" 2>/dev/null || stop "✕" "Couldn't download nocamera" "Check your connection and run it again."
fi

# 3. Apple's command line tools: looked for on disk first, which is fast; xcrun is asked only if they seem missing
dev=$(xcode-select -p 2>/dev/null || true)
if [ -z "$dev" ] || { [ ! -x "$dev/usr/bin/swiftc" ] && [ ! -x "$dev/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc" ]; }; then
  if ! xcrun --find swiftc >/dev/null 2>&1; then
    if xcode-select --install 2>&1 | grep -qi "already installed"; then
      stop "✕" "Apple's command line tools are installed but can't be found" \
        "Reset them with:  sudo xcode-select --reset" "then run nocamera again."
    fi
    stop "↓" "One thing first: Apple's command line tools" \
      "nocamera builds itself with them. They're free and take a few minutes." \
      "A window is opening now. Click Install, then run nocamera again."
  fi
fi
ok "Apple's command line tools"

# 4. the source
if [ -z "$here" ]; then
  { [ -z "$dl" ] || wait "$dl" 2>/dev/null; } && [ -s "$src" ] || stop "✕" "Couldn't download nocamera" "Check your connection and run it again."
  dl=""
  ok "Downloaded" "$(( $(wc -c < "$src") / 1024 )) KB, one Swift file"
else
  ok "Source" "nocamera.swift, beside this script"
fi

# 5. build, with a bar that eases toward the usual build time (skipped when a local build is newer than the source)
if [ -n "$here" ] && [ -x "$bin" ] && [ "$bin" -nt "$src" ]; then
  ok "Built already"
else
  start=$(date +%s)
  swiftc -Onone -suppress-warnings "$src" -o "$bin" 2>"$log" &
  pid=$!
  if [ -n "$TTY" ]; then
    printf '\033[?25l'
    t=0
    while kill -0 "$pid" 2>/dev/null; do
      line=$(awk -v t="$t" 'BEGIN {
        split("⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏", sp, " "); w = 24
        p = 1 - exp(-t / 70); if (p > 0.96) p = 0.96; n = int(p * w + 0.5)
        a = ""; for (i = 0; i < n; i++) a = a "━"; b = ""; for (i = n; i < w; i++) b = b "─"
        printf "%s\t%s\t%s\t%d", sp[t % 10 + 1], a, b, t / 10 }')
      IFS='	' read -r s a b sec <<EOT
$line
EOT
      printf '\r  %s Building  %s%s%s%s  %s%ss%s' "$s" "$a" "$D" "$b" "$R" "$D" "$sec" "$R"
      sleep 0.1; t=$((t + 1))
    done
  fi
  if ! wait "$pid"; then
    [ -n "$TTY" ] && printf '\r\033[2K\033[?25h'
    if grep -qi "license" "$log"; then
      stop "✕" "Xcode's license hasn't been accepted yet" "Open Xcode once and agree, or run:  sudo xcodebuild -license accept" "then run nocamera again."
    elif grep -qiE "SDK|could not build|failed to build module|module compiled with" "$log"; then
      stop "✕" "Your command line tools don't match this macOS" \
        "This usually happens after a macOS update. Reinstall them with:" \
        "sudo rm -rf /Library/Developer/CommandLineTools && xcode-select --install" "then run nocamera again."
    fi
    echo; echo "  ✕ ${B}The build failed${R}"
    sed 's/^/    /' "$log" | head -12
    echo; echo "    ${D}Please open an issue with this at github.com/os6/nocamera${R}"; echo
    exit 1
  fi
  pid=""
  if [ -n "$TTY" ]; then                                  # fill the bar, hold it a moment, then settle into a row
    printf '\r  ✓ Building  %s  ' "━━━━━━━━━━━━━━━━━━━━━━━━"; sleep 0.25; printf '\r\033[2K\033[?25h'
  fi
  [ -n "$here" ] && rm -f "$log"
  secs=$(( $(date +%s) - start )); [ "$secs" -eq 1 ] && unit=second || unit=seconds
  ok "Built" "in $secs $unit"
fi
echo
"$bin"
}

main "$@"
