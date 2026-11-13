#!/usr/bin/env bash
# Build GadgetCut and install a runnable copy into ~/Applications.
# Usage:
#   ./build_and_run.sh              # build, install, launch
#   ./build_and_run.sh --no-launch  # build and install only
#   NO_SIGN=1 ./build_and_run.sh    # unsigned local build (no team needed)
set -euo pipefail

cd "$(dirname "$0")"

LAUNCH=1
for arg in "$@"; do
  case "$arg" in
    --no-launch) LAUNCH=0 ;;
    --help|-h)
      sed -n '2,8p' "$0"
      exit 0
      ;;
  esac
done

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "error: xcodegen is not installed. Install with: brew install xcodegen" >&2
  exit 1
fi

echo "▸ Generating Xcode project"
xcodegen generate

echo "▸ Building Debug"
BUILD_ARGS=(
  -project GadgetCut.xcodeproj
  -scheme GadgetCut
  -configuration Debug
  -destination "platform=macOS"
  build
)
if [[ "${NO_SIGN:-0}" == "1" ]]; then
  BUILD_ARGS+=(CODE_SIGNING_ALLOWED=NO)
fi
xcodebuild "${BUILD_ARGS[@]}"

SETTINGS=$(xcodebuild \
  -project GadgetCut.xcodeproj \
  -scheme GadgetCut \
  -configuration Debug \
  -destination "platform=macOS" \
  -showBuildSettings 2>/dev/null)
BUILD_DIR=$(printf '%s\n' "$SETTINGS" | awk -F' = ' '/^[[:space:]]*TARGET_BUILD_DIR = /{print $2; exit}')
APP="$BUILD_DIR/GadgetCut.app"

if [[ ! -d "$APP" ]]; then
  echo "error: built app not found at $APP" >&2
  exit 1
fi

DEST_DIR="$HOME/Applications"
DEST="$DEST_DIR/GadgetCut.app"
mkdir -p "$DEST_DIR"
echo "▸ Installing to $DEST"
ditto "$APP" "$DEST"

if [[ "$LAUNCH" == "1" ]]; then
  echo "▸ Launching GadgetCut"
  open "$DEST"
fi

echo "✓ Done"
