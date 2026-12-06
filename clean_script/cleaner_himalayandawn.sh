#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Unified TV Debloat (CleanYourTV) + Launcher Setup (Himalayan Dawn)
# Usage:
#   ./clean-and-dawn.sh <TV_IP[:PORT]> [PAIRING_IP:PORT] [PAIRING_CODE]
#
# Examples:
#   # Standard Network ADB (port 5555):
#   ./clean-and-dawn.sh 192.168.1.50
#
#   # Google TV Streamer 4K / Wireless Debugging (already paired):
#   ./clean-and-dawn.sh 192.168.1.50:37123
#
#   # Google TV Streamer 4K / Wireless Debugging (first-time pair + connect):
#   ./clean-and-dawn.sh 192.168.1.50:37123 192.168.1.50:41234 123456
# ==============================================================================

TV_TARGET="${1:-}"
PAIR_TARGET="${2:-}"
PAIR_CODE="${3:-}"

if [[ -z "$TV_TARGET" ]]; then
  echo "Usage: $0 <TV_IP[:PORT]> [PAIRING_IP:PORT] [PAIRING_CODE]"
  exit 1
fi

# Default to port 5555 if no port was provided
if [[ "$TV_TARGET" != *:* ]]; then
  TV_ADDR="${TV_TARGET}:5555"
else
  TV_ADDR="$TV_TARGET"
fi

TV_IP="${TV_ADDR%%:*}"
TV_PORT="${TV_ADDR##*:}"

WORK_DIR="$(pwd)/tv-setup-workspace"
CLEAN_DIR="$WORK_DIR/cleanyourtv"
DAWN_DIR="$WORK_DIR/himalayan-dawn"
BACKUP_DIR="$WORK_DIR/backup-$(date +%Y%m%d-%H%M%S)"

for cmd in adb git python3 curl; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: '$cmd' is required but not installed."
    exit 1
  fi
done

mkdir -p "$WORK_DIR" "$BACKUP_DIR"

echo "=== [1/5] Connecting to TV ($TV_ADDR) ==="
if [[ -n "$PAIR_TARGET" && -n "$PAIR_CODE" ]]; then
  echo "Pairing with $PAIR_TARGET..."
  adb pair "$PAIR_TARGET" "$PAIR_CODE"
fi

adb connect "$TV_ADDR"
echo ">>> If prompted on the TV screen, tick 'Always allow from this computer' and press OK."
adb -s "$TV_ADDR" wait-for-device
echo "Connected to $(adb -s "$TV_ADDR" shell getprop ro.product.model | tr -d '\r')."

echo "=== [2/5] Backing up current TV package state ==="
adb -s "$TV_ADDR" shell pm list packages > "$BACKUP_DIR/packages-all.txt"
adb -s "$TV_ADDR" shell pm list packages -d > "$BACKUP_DIR/packages-disabled.txt"
adb -s "$TV_ADDR" shell getprop > "$BACKUP_DIR/getprop.txt"
echo "Backup saved to $BACKUP_DIR"

echo "=== [3/5] Fetching CleanYourTV & Himalayan Dawn ==="
if [[ ! -d "$CLEAN_DIR/.git" ]]; then
  git clone --depth 1 https://github.com/Gathin23/cleanyourtv.git "$CLEAN_DIR"
else
  git -C "$CLEAN_DIR" pull --ff-only
fi

if [[ ! -d "$DAWN_DIR/.git" ]]; then
  git clone --depth 1 https://github.com/theganeshlife/himalayan-dawn.git "$DAWN_DIR"
else
  git -C "$DAWN_DIR" pull --ff-only
fi

echo "=== [4/5] Running CleanYourTV Telemetry Audit & Debloat (Skipping Launcher) ==="
export TV_HOST="$TV_IP"
export TV_PORT="$TV_PORT"
export ANDROID_SERIAL="$TV_ADDR"

# Check if a matching model list exists in CleanYourTV's examples/, otherwise audit via privacy.py
DEVICE_MODEL="$(adb -s "$TV_ADDR" shell getprop ro.product.model | tr -d '\r' | tr '[:upper:] ' '[:lower:]-')"
MATCHED_LIST=""
if compgen -G "$CLEAN_DIR/examples/*${DEVICE_MODEL}*/debloat.txt" > /dev/null; then
  MATCHED_LIST=$(ls "$CLEAN_DIR"/examples/*"${DEVICE_MODEL}"*/debloat.txt | head -n 1)
  echo "Found verified debloat list: $MATCHED_LIST"
else
  echo "No exact prebuilt model folder found for '$DEVICE_MODEL'."
  echo "Running CleanYourTV's privacy scanner to generate a candidate list..."
  MATCHED_LIST="$BACKUP_DIR/custom-debloat.txt"
  python3 "$CLEAN_DIR/tools/privacy.py" --serial "$TV_ADDR" --output "$MATCHED_LIST" || true
fi

if [[ -f "$MATCHED_LIST" && -s "$MATCHED_LIST" ]]; then
  # Filter out any line that touches launcherx or setupwraith so Himalayan Dawn's script handles them cleanly
  FILTERED_LIST="$BACKUP_DIR/debloat-filtered.txt"
  grep -Ev 'launcherx|setupwraith|^\s*#|^\s*$' "$MATCHED_LIST" | awk '{print $1}' > "$FILTERED_LIST" || true

  echo "The following packages will be disabled (via pm disable-user --user 0):"
  cat "$FILTERED_LIST"
  read -r -p "Proceed with disabling these packages? [y/N] " CONFIRM
  if [[ "$CONFIRM" =~ ^[Yy]$ ]]; then
    if [[ -x "$CLEAN_DIR/tools/disable.sh" ]]; then
      bash "$CLEAN_DIR/tools/disable.sh" "$FILTERED_LIST"
    else
      while IFS= read -r pkg; do
        [[ -z "$pkg" ]] && continue
        echo "Disabling $pkg..."
        adb -s "$TV_ADDR" shell pm disable-user --user 0 "$pkg" || echo "  (Skipped or not present: $pkg)"
      done < "$FILTERED_LIST"
    fi
    # Flush package state to disk before launcher takeover
    adb -s "$TV_ADDR" shell sync
    sleep 5
  else
    echo "Skipped package disabling."
  fi
else
  echo "No candidate telemetry list generated; proceeding directly to Himalayan Dawn."
fi

echo "=== [5/5] Installing Himalayan Dawn Launcher & Screensaver ==="
APK_PATH="$DAWN_DIR/HimalayanDawnTV.apk"
if [[ ! -f "$APK_PATH" ]]; then
  echo "Downloading latest HimalayanDawnTV.apk from GitHub Releases..."
  APK_URL=$(curl -fsSL https://api.github.com/repos/theganeshlife/himalayan-dawn/releases/latest \
    | python3 -c "import sys, json; assets = json.load(sys.stdin).get('assets', []); print(next((a['browser_download_url'] for a in assets if a['name'].endswith('.apk')), ''))")
  if [[ -z "$APK_URL" ]]; then
    echo "Error: Could not find release APK URL. Download HimalayanDawnTV.apk manually into $DAWN_DIR."
    exit 1
  fi
  curl -fL "$APK_URL" -o "$APK_PATH"
fi

# Run Himalayan Dawn's setup script (installs APK, disables stock launcher/Ambient Mode, sets screensaver)
bash "$DAWN_DIR/scripts/setup-tv.sh" "$TV_ADDR" "$APK_PATH"

echo ""
echo "=============================================================================="
echo "Done! Press the HOME button on your TV remote to open Himalayan Dawn."
echo "SECURITY REMINDER: Turn off USB / Wireless debugging in Developer Options now."
echo "Backup & undo files saved in: $BACKUP_DIR"
echo "=============================================================================="