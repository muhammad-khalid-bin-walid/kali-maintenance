#!/bin/bash
# Pre-maintenance hook: Warn if uptime is low (system may have been recently rebooted)
set -euo pipefail

uptime_seconds=$(awk '{print int($1)}' /proc/uptime 2>/dev/null || echo 0)
uptime_minutes=$((uptime_seconds / 60))

if (( uptime_minutes < 10 )); then
    echo "[HOOK] WARNING: System uptime is only ${uptime_minutes} minutes"
    echo "[HOOK] Recommend waiting before full maintenance"
fi
echo "[HOOK] Uptime: ${uptime_minutes} minutes"
