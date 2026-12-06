#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Build com.rajkarnikar.tv APK, install it, set it as Home & Screensaver,
# and uninstall the original app.himalayandawn.tv package.
#
# Usage:
#   ./replace_old_himalayandawn.sh <TV_IP:PORT> [APK_PATH]
#
# Example (build and install automatically):
#   ./replace_old_himalayandawn.sh 192.168.10.97:42837
# Example (install an existing APK):
#   ./replace_old_himalayandawn.sh 192.168.10.97:42837 tv/build/outputs/apk/debug/tv-debug.apk
# ==============================================================================

TV_ADDR="${1:-}"
APK_ARG="${2:-}"
NEW_PKG="com.rajkarnikar.tv"
OLD_PKG="app.himalayandawn.tv"
stock_launchers=(com.google.android.tvlauncher com.google.android.apps.tv.launcherx)

if [[ -z "$TV_ADDR" ]]; then
  echo "Usage: $0 <TV_IP:PORT> [APK_PATH]"
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_ROOT"

echo "=== [1/5] Connecting to $TV_ADDR ==="
adb connect "$TV_ADDR" >/dev/null
if ! adb -s "$TV_ADDR" get-state >/dev/null 2>&1; then
  echo "Error: Cannot reach $TV_ADDR. Confirm Wireless debugging is enabled and paired."
  exit 1
fi
echo "Connected to $(adb -s "$TV_ADDR" shell getprop ro.product.model | tr -d '\r')."

echo "=== [2/5] Building or installing APK ==="
if [[ -n "$APK_ARG" ]]; then
  if [[ ! -f "$APK_ARG" ]]; then
    echo "Error: APK not found: $APK_ARG"
    exit 1
  fi
  APK_PATH="$APK_ARG"
else
  export JAVA_HOME="${JAVA_HOME:-/usr/lib/jvm/java-17-openjdk-amd64}"
  export PATH="$JAVA_HOME/bin:$PATH"
  ./gradlew :tv:assembleDebug
  APK_PATH=$(find tv/build/outputs/apk/debug -name "*.apk" -print | head -n 1)
fi

if [[ -z "${APK_PATH:-}" || ! -f "$APK_PATH" ]]; then
  echo "Error: No APK was found to install."
  exit 1
fi
adb -s "$TV_ADDR" install -r "$APK_PATH"
echo "Installed APK: $APK_PATH"

# Confirm the new package exists before changing Home or disabling stock launchers.
adb -s "$TV_ADDR" shell pm list packages | tr -d '\r' | grep -q "^package:${NEW_PKG}$" || {
  echo "Error: $NEW_PKG was not installed."
  exit 1
}

echo "=== [3/5] Setting Home launcher and screensaver to $NEW_PKG ==="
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
adb -s "$TV_ADDR" shell settings put secure screensaver_enabled 1

# Switch to the new Home before uninstalling the old package.
adb -s "$TV_ADDR" shell input keyevent KEYCODE_HOME

echo "=== [4/5] Disabling stock launchers to prevent homepage fallback ==="
for launcher in "${stock_launchers[@]}"; do
  if adb -s "$TV_ADDR" shell pm list packages | tr -d '\r' | grep -q "^package:$launcher$"; then
    adb -s "$TV_ADDR" shell pm disable-user --user 0 "$launcher"
    echo "Disabled stock launcher: $launcher"
  else
    echo "Stock launcher $launcher is not installed."
  fi
done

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