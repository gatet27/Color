#!/bin/sh
# Builds nocamera as one program for Apple silicon and Intel Macs.
#
#   ./build.sh            build ./nocamera (signed for this Mac only)
#   ./build.sh release    also sign it with your Developer ID, have Apple notarize it, and make
#                         dist/nocamera.zip, which runs on any Mac without security warnings
set -e
mode="$1"
cd "$(dirname "$0")"

fail() {
    printf '\n  nocamera: %s\n\n' "$1" >&2
    exit 1
}

[ "$(uname -s)" = "Darwin" ] || fail "this builds on macOS only (it reads a MacBook's light sensor)."

# /usr/bin/swiftc exists even without developer tools (it only offers to install them), so ask xcode-select.
{ xcode-select -p >/dev/null 2>&1 && command -v swiftc >/dev/null 2>&1; } || fail "Swift isn't installed. Install Apple's Command Line Tools:

    xcode-select --install

  then run ./build.sh again."

# Swift 5.7 or newer (Xcode 14 or later).
version=$(swiftc --version 2>/dev/null | sed -n 's/.*Swift version \([0-9]*\)\.\([0-9]*\).*/\1 \2/p')
set -- $version
if [ -z "$1" ] || [ "$1" -lt 5 ] || { [ "$1" -eq 5 ] && [ "$2" -lt 7 ]; }; then
    fail "this needs Swift 5.7 or newer, and found ${1:-?}.${2:-?}. Update Xcode or the Command Line Tools
  (Software Update, or: xcode-select --install)."
fi

mkdir -p build
echo "building for Apple silicon…"
swiftc -O -suppress-warnings -target arm64-apple-macos12 nocamera.swift -o build/nocamera-arm64 \
    || fail "the Apple silicon build failed (errors above). Make sure Xcode or the Command Line Tools are up to date."
echo "building for Intel…"
# macOS 12 on Intel links Swift libraries that only full Xcode has for Intel. With only the Command Line
# Tools, build for macOS 13 instead, but never for a release, which has to run on macOS 12.
if ! swiftc -O -suppress-warnings -target x86_64-apple-macos12 nocamera.swift -o build/nocamera-x86_64 2>/dev/null; then
    [ "$mode" = "release" ] && fail "a release needs the Intel build for macOS 12, which needs full Xcode. Switch to it:

    sudo xcode-select -s /Applications/Xcode.app/Contents/Developer

  then run ./build.sh release again."
    echo "  (Intel for macOS 12 needs full Xcode, so this build is for macOS 13 and later)"
    swiftc -O -suppress-warnings -target x86_64-apple-macos13 nocamera.swift -o build/nocamera-x86_64 \
        || fail "the Intel build failed (errors above). Make sure Xcode or the Command Line Tools are up to date."
fi

lipo -create build/nocamera-arm64 build/nocamera-x86_64 -output build/nocamera
codesign -s - -f build/nocamera 2>/dev/null
mv -f build/nocamera nocamera     # a rename, so a copy that's already running isn't disturbed
echo "built ./nocamera ($(lipo -archs nocamera)). Run it with: ./nocamera"

[ "$mode" = "release" ] || exit 0

# Release: Developer ID signature (with the hardened runtime Apple requires), then notarization.
identity=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -n 1)
[ -n "$identity" ] || fail "no Developer ID Application certificate in your keychain. Add one in Xcode:
  Settings > Accounts > your team > Manage Certificates > + > Developer ID Application,
  then run ./build.sh release again."

# The saved notary sign-in: NOTARY_PROFILE if set, else one saved as "nocamera" or "nospeaker".
profile="$NOTARY_PROFILE"
if [ -z "$profile" ]; then
    for p in nocamera nospeaker; do
        if xcrun notarytool history --keychain-profile "$p" >/dev/null 2>&1; then profile=$p; break; fi
    done
fi
[ -n "$profile" ] && xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 || fail "no saved notary sign-in. Save one once (it asks for an app-specific password,
  made at account.apple.com > Sign-In and Security > App-Specific Passwords):

    xcrun notarytool store-credentials nocamera --apple-id <your Apple ID> --team-id <your team ID>

  then run ./build.sh release again."

echo "signing with $identity…"
codesign --force --options runtime --timestamp --sign "$identity" nocamera
codesign --verify --strict nocamera

mkdir -p dist
rm -f dist/nocamera.zip
ditto -c -k --norsrc --noextattr nocamera dist/nocamera.zip    # the program alone, at the top of the zip

echo "sending to Apple for notarization (usually a minute or two)…"
xcrun notarytool submit dist/nocamera.zip --keychain-profile "$profile" --wait \
    || fail "notarization didn't pass. See why with: xcrun notarytool log <submission id> --keychain-profile $profile"

codesign --verify --strict -R="notarized" --check-notarization nocamera \
    || fail "Apple accepted it, but macOS can't confirm the notarization yet. Try again in a minute."
echo "released: dist/nocamera.zip, signed and notarized. Attach it to the GitHub release."
