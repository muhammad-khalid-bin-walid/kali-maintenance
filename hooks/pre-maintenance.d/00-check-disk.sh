#!/bin/bash
# Pre-maintenance hook: Ensure sufficient disk space
set -euo pipefail

required_gb=2
available_kb=$(df / --output=avail 2>/dev/null | tail -1)
available_gb=$((available_kb / 1024 / 1024))

if (( available_gb < required_gb )); then
    echo "[HOOK] WARNING: Only ${available_gb} GB free on / (need ${required_gb} GB)"
    exit 1
fi
echo "[HOOK] Disk check: ${available_gb} GB available on /"
