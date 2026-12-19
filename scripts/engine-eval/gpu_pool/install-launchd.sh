#!/bin/bash
# Installs the GPU pool sweep as a launchd agent on this Mac (#339). Re-running replaces it.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
dst="$HOME/Library/LaunchAgents/com.marvin.seal-gpu-pool.plist"
sed "s#__HOME__#$HOME#g" "$here/com.marvin.seal-gpu-pool.plist" > "$dst"
plutil -lint "$dst" >/dev/null
launchctl bootout "gui/$(id -u)/com.marvin.seal-gpu-pool" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$dst"
echo "installed $dst"
