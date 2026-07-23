#!/bin/bash
# Pre-maintenance hook: Check if reboot is pending
set -euo pipefail

reboot_pending=false

# Check for reboot-required flag
if [[ -f /var/run/reboot-required ]]; then
    echo "[HOOK] WARNING: Reboot is pending (flag: /var/run/reboot-required)"
    reboot_pending=true
fi

# Check for pending kernel upgrade
local current_version installed_version
current_version=$(uname -r)
installed_version=$(dpkg -l linux-image-* 2>/dev/null | awk '/^ii/ {print $2}' | sort -V | tail -1 | sed 's/linux-image-//' || echo "")

if [[ -n "$installed_version" && "$current_version" != "$installed_version" ]]; then
    echo "[HOOK] WARNING: New kernel available (${installed_version}) but booted ${current_version}"
    reboot_pending=true
fi

if $reboot_pending; then
    echo "[HOOK] Recommend rebooting after maintenance completes"
fi
