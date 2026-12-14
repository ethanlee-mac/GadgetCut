#!/usr/bin/env bash
# Build GadgetCut and install the one and only copy into ~/Applications.
# System-wide /Applications is intentionally NOT used (rules/downloads.md §6).
set -euo pipefail
cd "$(dirname "$0")/.."

DERIVED="$HOME/Library/Developer/Xcode/DerivedData/GadgetCut-efqmrqhvlbbxckdrnpfqdiaroqwb"
DEST="$HOME/Applications/GadgetCut.app"
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

xcodebuild -project GadgetCut.xcodeproj -scheme GadgetCut \
  -configuration Debug -derivedDataPath "$DERIVED" build >/dev/null

pkill -f "GadgetCut.app/Contents/MacOS/GadgetCut" 2>/dev/null || true
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
ditto "$DERIVED/Build/Products/Debug/GadgetCut.app" "$DEST"

# Dev builds must not compete with the installed copy in LaunchServices.
"$LSREG" -u "$DERIVED/Build/Products/Debug/GadgetCut.app" 2>/dev/null || true
"$LSREG" -f -R -trusted "$DEST"

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$DEST/Contents/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$DEST/Contents/Info.plist")
echo "installed $VERSION ($BUILD) -> $DEST"
