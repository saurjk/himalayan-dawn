#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Build com.rajkarnikar.tv APK, install it, set it as Home & Screensaver,
# and uninstall the original app.himalayandawn.tv package.
#
# Usage:
#   ./deploy-custom.sh <TV_IP:PORT>
#
# Example:
#   ./deploy-custom.sh 192.168.10.97:42837
# adb -s 192.168.10.97:<CURRENT_PORT> shell pm list packages | grep -E 'rajkarnikar|himalayan'
# ==============================================================================

TV_ADDR="${1:-}"
NEW_PKG="com.rajkarnikar.tv"
OLD_PKG="app.himalayandawn.tv"

if [[ -z "$TV_ADDR" ]]; then
  echo "Usage: $0 <TV_IP:PORT>"
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "=== [1/5] Connecting to $TV_ADDR ==="
adb connect "$TV_ADDR" >/dev/null
if ! adb -s "$TV_ADDR" get-state >/dev/null 2>&1; then
  echo "Error: Cannot reach $TV_ADDR. Confirm Wireless debugging is enabled and paired."
  exit 1
fi
echo "Connected to $(adb -s "$TV_ADDR" shell getprop ro.product.model | tr -d '\r')."

echo "=== [2/5] Building debug APK with Gradle ==="
./gradlew :tv:assembleDebug

APK_PATH=$(find tv/build/outputs/apk/debug -name "*.apk" | head -n 1)
if [[ -z "$APK_PATH" || ! -f "$APK_PATH" ]]; then
  echo "Error: Build finished, but no APK was found under tv/build/outputs/apk/debug/."
  exit 1
fi
echo "Built APK: $APK_PATH"

echo "=== [3/5] Installing $NEW_PKG (-r updates in place on future runs) ==="
adb -s "$TV_ADDR" install -r "$APK_PATH"

echo "=== [4/5] Binding Home launcher and screensaver to $NEW_PKG ==="
# Resolve exact exported HOME activity and DreamService class names automatically
HOME_COMPONENT=$(adb -s "$TV_ADDR" shell cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME "$NEW_PKG" | tail -n 1 | tr -d '\r')
if [[ "$HOME_COMPONENT" != "${NEW_PKG}/"* ]]; then
  HOME_COMPONENT="${NEW_PKG}/com.rajkarnikar.tv.HomeActivity"
fi

DREAM_COMPONENT=$(adb -s "$TV_ADDR" shell cmd package query-services --brief -a android.service.dreams.DreamService | grep "^${NEW_PKG}/" | head -n 1 | tr -d '\r' || true)
if [[ -z "$DREAM_COMPONENT" ]]; then
  DREAM_COMPONENT="${NEW_PKG}/com.rajkarnikar.tv.DawnDreamService"
fi

echo "Setting Home activity to: $HOME_COMPONENT"
adb -s "$TV_ADDR" shell cmd package set-home-activity "$HOME_COMPONENT"

echo "Setting Screensaver to:   $DREAM_COMPONENT"
adb -s "$TV_ADDR" shell settings put secure screensaver_components "$DREAM_COMPONENT"

echo "=== [5/5] Uninstalling original $OLD_PKG ==="
if adb -s "$TV_ADDR" shell pm list packages | tr -d '\r' | grep -q "^package:${OLD_PKG}$"; then
  adb -s "$TV_ADDR" uninstall "$OLD_PKG"
else
  echo "Original $OLD_PKG is already uninstalled."
fi

# Launch the new Home screen immediately
adb -s "$TV_ADDR" shell input keyevent KEYCODE_HOME

echo ""
echo "Done! Verify on your TV that com.rajkarnikar.tv is open and loading your photos."
echo "Reminder: Turn off Wireless debugging in Developer Options and reconnect Ethernet when finished."