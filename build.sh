#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

# Universal binary (Apple Silicon + Intel); --arch needs Xcode, separate triples work with the Command Line Tools.
for arch in arm64 x86_64; do
  swift build -c release --triple "$arch-apple-macosx14.0"
done

APP=build/Taskbar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
lipo -create .build/arm64-apple-macosx/release/Taskbar .build/x86_64-apple-macosx/release/Taskbar \
  -output "$APP/Contents/MacOS/Taskbar"
cp Info.plist "$APP/Contents/Info.plist"
# The key lives in its own keychain, unlocked only while signing: anyone who can sign with it inherits
# Taskbar's Accessibility grant. Create it with ./setup-signing.sh.
KEYCHAIN=~/Library/Keychains/taskbar-signing.keychain-db
CERT=$(security find-certificate -c "Taskbar Local Signing" -Z "$KEYCHAIN" | awk '/SHA-1/ {print $NF}')
security unlock-keychain "$KEYCHAIN"
trap 'security lock-keychain "$KEYCHAIN"' EXIT
codesign --force --sign "$CERT" \
  -r="designated => identifier \"io.github.dadebulba.taskbar\" and certificate leaf = H\"$CERT\"" "$APP"
security lock-keychain "$KEYCHAIN"

# Disk image for GitHub Releases: drag Taskbar onto the Applications shortcut.
STAGE=build/dmg
rm -rf "$STAGE" build/Taskbar.dmg
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname Taskbar -srcfolder "$STAGE" -format UDZO -quiet build/Taskbar.dmg
rm -rf "$STAGE"

pkill -x Taskbar || true
rm -rf ~/Applications/Taskbar.app
cp -R "$APP" ~/Applications/Taskbar.app
echo "Installed ~/Applications/Taskbar.app"
