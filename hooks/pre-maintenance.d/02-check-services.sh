#!/bin/bash
# Pre-maintenance hook: Check critical services are running
set -euo pipefail

critical_services=(
    "systemd-journald"
    "systemd-logind"
    "dbus"
    "networking"
)

all_running=true
for svc in "${critical_services[@]}"; do
    if systemctl is-active --quiet "$svc" 2>/dev/null; then
        echo "[HOOK] Service ${svc}: running"
    else
        echo "[HOOK] WARNING: Service ${svc} is NOT running"
        all_running=false
    fi
done

if ! $all_running; then
    echo "[HOOK] Some critical services are down — maintenance may be affected"
fi
