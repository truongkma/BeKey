#!/bin/sh
# ./build.sh          -> test engine + build build/BeKey.app
# ./build.sh install  -> also install into ~/Library/Input Methods and enable it
set -e
MODE=$1   # saved: the signing step below reuses "$@" for the keychain list
cd "$(dirname "$0")"
mkdir -p build

swiftc -swift-version 5 Sources/Engine.swift Tests/main.swift -o build/enginetest
./build/enginetest
swiftc -swift-version 5 Sources/Engine.swift Sources/KeyTap.swift Sources/InputController.swift Sources/SecureInput.swift Tests/controller/main.swift -o build/controllertest
./build/controllertest | tail -1

APP=build/BeKey.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# swiftc targets the build machine's macOS and CPU by default; Info.plist and the cask promise macOS 13+
# on Apple silicon and Intel, so build both slices for macOS 13 and join them.
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" Sources/*.swift -o "build/BeKey-$arch"
done
lipo -create build/BeKey-arm64 build/BeKey-x86_64 -output "$APP/Contents/MacOS/BeKey"
rm -f build/BeKey-arm64 build/BeKey-x86_64
cp Info.plist "$APP/Contents/"
[ -f build/icon.tiff ] || swift -swift-version 5 tools/icon.swift build/icon.tiff
cp build/icon.tiff "$APP/Contents/Resources/"
# A fixed certificate keeps the code identity stable across builds, so macOS keeps the Accessibility
# permission (ad-hoc signing changes identity every build). Falls back to ad-hoc without it.
KC="$HOME/.config/bekey/signing.keychain-db"
if [ -f "$KC" ]; then
  ORIG=$(security list-keychains -d user | sed 's/^ *"//; s/"$//')
  set --
  while IFS= read -r k; do [ -n "$k" ] && set -- "$@" "$k"; done <<EOF
$ORIG
EOF
  trap 'security list-keychains -d user -s "$@"' EXIT   # always restore the user's keychain search list
  security list-keychains -d user -s "$@" "$KC"
  security unlock-keychain -p "$(cat "$HOME/.config/bekey/kcpass")" "$KC"
  codesign --force --sign "BeKey Local Signing" "$APP"
  security list-keychains -d user -s "$@"
  trap - EXIT
else
  codesign --force --sign - "$APP"
fi
# A second registered copy with the same bundle id makes macOS drop BeKey from the enabled
# input sources ("inactive", switches straight back to ABC): never leave the build copy registered.
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREG" -u "$APP" 2>/dev/null || true
echo "built $APP"

if [ "$MODE" = install ]; then
  DEST="${HOME:?}/Library/Input Methods/BeKey.app"
  pkill -x BeKey || true          # stop the old binary; relaunched below
  # Overwrite in place: deleting the bundle first makes Input Sources lose track of BeKey
  # (it stays listed but can no longer be selected until removed and re-added).
  mkdir -p "$DEST" && ditto "$APP" "$DEST"
  rm -rf "$APP"                   # same reason: no second copy of BeKey on disk
  "$DEST/Contents/MacOS/BeKey" --install || true
  open "$DEST" || true            # macOS does not always relaunch a killed input method by itself
fi
