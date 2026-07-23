#!/bin/bash
# Post-maintenance hook: Log summary of system state
set -euo pipefail

echo "[HOOK] Post-maintenance system state:"
echo "  Kernel: $(uname -r)"
echo "  Uptime: $(awk '{printf "%d min", int($1/60)}' /proc/uptime 2>/dev/null || echo 'N/A')"
echo "  Load:   $(awk '{print $1, $2, $3}' /proc/loadavg 2>/dev/null || echo 'N/A')"
echo "  Disk:   $(df -h / | awk 'NR==2 {print $3 "/" $2 " (" $5 ")"}')"
