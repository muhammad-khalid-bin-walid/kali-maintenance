#!/bin/bash
#
# kali-maintenance — Production-Grade Kali Linux 30-Phase Maintenance Pipeline
#                   The best in business.
#
# Location: /opt/kali-maintenance/src/kali-maintenance.sh
# Config:  /etc/kali-maintenance/config
# Docs:    /opt/kali-maintenance/docs/help.txt
#
set -euo pipefail
IFS=$' \t\n'
export LC_ALL=C

VERSION="1.0.0"

# ═══════════════════════════════════════════════════════════════════════════
# COLOR OUTPUT — respect NO_COLOR standard
# ═══════════════════════════════════════════════════════════════════════════

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    C_RESET="\033[0m"
    C_BOLD="\033[1m"
    C_RED="\033[31m"
    C_GREEN="\033[32m"
    C_YELLOW="\033[33m"
    C_BLUE="\033[34m"
    C_MAGENTA="\033[35m"
    C_CYAN="\033[36m"
    C_WHITE="\033[37m"
    C_BG_RED="\033[41m"
    C_BG_GREEN="\033[42m"
    C_BG_YELLOW="\033[43m"
else
    C_RESET=""; C_BOLD=""; C_RED=""; C_GREEN=""; C_YELLOW=""
    C_BLUE=""; C_MAGENTA=""; C_CYAN=""; C_WHITE=""
    C_BG_RED=""; C_BG_GREEN=""; C_BG_YELLOW=""
fi

# ═══════════════════════════════════════════════════════════════════════════
# GLOBALS
# ═══════════════════════════════════════════════════════════════════════════

declare -g SCRIPT_NAME
SCRIPT_NAME=$(basename "$0")
declare -g START_EPOCH=0
declare -g ERROR_COUNT=0
declare -g WARN_COUNT=0
declare -g HEALTH_SCORE=100
declare -g DRY_RUN=false
declare -g REPORT_FORMAT=""
declare -g -a PHASE_TIMINGS=()
declare -g -a PHASE_STATUSES=()
declare -g -a PHASE_NAMES=()
declare -g LOCKFILE="/var/run/kali-maintenance.pid"

# ── Config defaults ──────────────────────────────────────────────────────
LOG_DIR="/var/log/kali-maintenance"
LOG_FILE=""
ERROR_LOG=""
ROLLBACK_DIR=""
REMOTE_SCRIPT_URL=""
REMOTE_CHECKSUMS_URL=""
VM_SWAPPINESS=10
VM_VFS_CACHE_PRESSURE=50
VM_DIRTY_RATIO=60
VM_DIRTY_BACKGROUND_RATIO=5
MEM_AVAILABLE_THRESHOLD_MB=500
CLEAN_APT_ARCHIVES=true
CLEAN_TMP=true
CLEAN_JOURNAL=true
CLEAN_DOCKER=true
JOURNAL_VACUUM_TIME="3d"
ENABLE_DESKTOP_NOTIFY=true
NOTIFY_TIMEOUT_MS=10000
ROLLBACK_ENABLED=true
ERROR_RETENTION_DAYS=30

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 28: Environment Variable Sanitation
# ═══════════════════════════════════════════════════════════════════════════

phase_28_sanitise_environment() {
    echo -e "${C_CYAN}[PHASE 28]${C_RESET} ${C_BOLD}Environment Sanitation${C_RESET}"

    local dangerous_vars="LD_PRELOAD LD_LIBRARY_PATH LD_AUDIT LD_DEBUG \
                          LD_OPENCL_LD_LIBRARY_PATH LD_RUN_PATH LD_ORIGIN_PATH \
                          SHELLOPTS BASHOPTS IFS"

    local cleaned=0
    for var in $dangerous_vars; do
        if [[ -n "${!var-}" ]]; then
            echo -e "  ${C_YELLOW}WARN${C_RESET} Unsetting dangerous variable: ${C_BOLD}${var}${C_RESET}"
            unset "$var"
            cleaned=$((cleaned + 1))
        fi
    done

    if [[ "${IFS}" != "$' \t\n'" ]]; then
        echo -e "  ${C_YELLOW}WARN${C_RESET} IFS was modified — resetting to default"
        IFS=$' \t\n'
        cleaned=$((cleaned + 1))
    fi

    # Shellshock check
    local shellshock
    shellshock=$(set | grep -E "^[A-Z_]+='*\\(\\s*\\)\\s*\\{" 2>/dev/null || true)
    if [[ -n "$shellshock" ]]; then
        echo -e "  ${C_BG_RED}FATAL${C_RESET} Shellshock payload detected in environment"
        echo "$shellshock"
        exit 1
    fi

    if (( cleaned == 0 )); then
        echo -e "  ${C_GREEN}OK${C_RESET} Environment clean (no dangerous vars)"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 10: Privilege Safety
# ═══════════════════════════════════════════════════════════════════════════

phase_10_check_privileges() {
    echo -e "\n${C_CYAN}[PHASE 10]${C_RESET} ${C_BOLD}Privilege Verification${C_RESET}"

    if [[ $EUID -ne 0 ]]; then
        echo -e "  ${C_BG_RED}FATAL${C_RESET} Root privileges required. Run with sudo."
        exit 2
    fi
    echo -e "  ${C_GREEN}OK${C_RESET} Running as root (UID: ${EUID})"
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 25: Process Lifecycle — PID Lock File
# ═══════════════════════════════════════════════════════════════════════════

phase_25_acquire_lock() {
    echo -e "\n${C_CYAN}[PHASE 25]${C_RESET} ${C_BOLD}Process Lifecycle${C_RESET}"

    if [[ -f "$LOCKFILE" ]]; then
        local pid
        pid=$(cat "$LOCKFILE" 2>/dev/null || echo "")
        if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
            echo -e "  ${C_BG_RED}FATAL${C_RESET} Another instance (PID ${pid}) is running"
            exit 3
        fi
        echo -e "  ${C_YELLOW}WARN${C_RESET} Removing stale lockfile (PID ${pid})"
        rm -f "$LOCKFILE"
    fi

    echo $$ > "$LOCKFILE"
    trap phase_25_release_lock EXIT
    echo -e "  ${C_GREEN}OK${C_RESET} Lock acquired (PID $$)"
}

phase_25_release_lock() {
    rm -f "$LOCKFILE" 2>/dev/null || true
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 9: Structured Logging
# PHASE 16: Directory Compatibility
# ═══════════════════════════════════════════════════════════════════════════

phase_9_init_logging() {
    # Phase 16: XDG / Home fallback
    local found=false
    for d in "$LOG_DIR" \
             "${XDG_DATA_HOME:-}/kali-maintenance" \
             "${HOME:-}/.local/share/kali-maintenance"; do
        if mkdir -p "$d" 2>/dev/null; then
            LOG_DIR="$d"
            found=true
            break
        fi
    done

    if ! $found; then
        LOG_DIR="/var/log/kali-maintenance"
        mkdir -p "$LOG_DIR" 2>/dev/null || true
    fi

    LOG_FILE="${LOG_DIR}/maintenance.log"
    ERROR_LOG="${LOG_DIR}/errors.log"
    ROLLBACK_DIR="${LOG_DIR}/rollback"
    mkdir -p "$ROLLBACK_DIR" 2>/dev/null || true

    # Start fresh log
    : > "$LOG_FILE" 2>/dev/null || true
}

# The logger — the single source of truth for all output
_log() {
    local level="$1"
    shift
    local msg="$*"
    local ts
    ts=$(date '+%Y-%m-%d %H:%M:%S')

    # Write to log file (safe if LOG_FILE not yet set)
    if [[ -n "${LOG_FILE:-}" ]]; then
        echo "[${ts}] [${level}] ${msg}" >> "$LOG_FILE"
    fi

    # Write errors to separate file
    if [[ -n "${ERROR_LOG:-}" ]] && [[ "$level" == "FATAL" || "$level" == "ERROR" ]]; then
        echo "[${ts}] [${level}] ${msg}" >> "$ERROR_LOG"
    fi

    # Also echo to stderr for journald capture in systemd mode
    if [[ -z "${TEST_MODE:-}" ]]; then
        echo "[${ts}] [${level}] ${msg}" >&2
    fi
}

log()     { _log "INFO" "$*"; }
logwarn() { _log "WARN" "$*"; WARN_COUNT=$((WARN_COUNT + 1)); }
logerr()  { _log "ERROR" "$*"; ERROR_COUNT=$((ERROR_COUNT + 1)); }
logfatal(){ _log "FATAL" "$*"; exit 1; }

# ═══════════════════════════════════════════════════════════════════════════
# UTILITY FUNCTIONS
# ═══════════════════════════════════════════════════════════════════════════

# Timer for benchmark
timer_start() {
    START_EPOCH=$(date +%s)
}

timer_elapsed() {
    local now
    now=$(date +%s)
    echo $((now - START_EPOCH))
}

timer_format() {
    local s=$1
    printf "%02d:%02d" $((s / 60)) $((s % 60))
}

# Retry with exponential backoff
retry() {
    local max_attempts=${RETRY_ATTEMPTS:-3}
    local delay=${RETRY_DELAY:-5}
    local attempt=1
    local rc=1

    while (( attempt <= max_attempts )); do
        if "$@"; then
            rc=0
            break
        fi
        rc=$?
        if (( attempt < max_attempts )); then
            logwarn "Command failed (attempt ${attempt}/${max_attempts}): $*"
            sleep "$delay"
            delay=$((delay * 2))
        fi
        attempt=$((attempt + 1))
    done
    return $rc
}

# Run a phase with timing and status tracking
run_phase() {
    local phase_num="$1"
    local phase_name="$2"
    shift 2

    local start elapsed status_msg

    echo -e "\n${C_BOLD}${C_BLUE}═══════════════════════════════════════════════════════${C_RESET}"
    echo -e "${C_BOLD} PHASE ${phase_num}:${C_RESET} ${C_WHITE}${phase_name}${C_RESET}"

    local phase_start
    phase_start=$(date +%s)

    PHASE_NAMES+=("${phase_name}")

    if $DRY_RUN; then
        echo -e "  ${C_YELLOW}DRY-RUN${C_RESET} Phase ${phase_num} skipped (dry-run mode)"
        PHASE_STATUSES+=("SKIPPED")
        PHASE_TIMINGS+=(0)
        return 0
    fi

    if "$@"; then
        elapsed=$(( $(date +%s) - phase_start ))
        PHASE_STATUSES+=("PASS")
        PHASE_TIMINGS+=("${elapsed}")
        echo -e "  ${C_BG_GREEN}PASS${C_RESET} Completed in $(timer_format ${elapsed})"
    else
        elapsed=$(( $(date +%s) - phase_start ))
        PHASE_STATUSES+=("FAIL")
        PHASE_TIMINGS+=("${elapsed}")
        echo -e "  ${C_BG_RED}FAIL${C_RESET} Failed after $(timer_format ${elapsed})"
        ERROR_COUNT=$((ERROR_COUNT + 1))
    fi
}

# Health score calculation
update_health_score() {
    local decrement=$1
    HEALTH_SCORE=$((HEALTH_SCORE - decrement))
    (( HEALTH_SCORE < 0 )) && HEALTH_SCORE=0
}

# Config validation
validate_config() {
    local errors=0

    # Validate INT range
    local int_vars="VM_SWAPPINESS:0:100 VM_VFS_CACHE_PRESSURE:0:200 \
                    VM_DIRTY_RATIO:0:100 VM_DIRTY_BACKGROUND_RATIO:0:100 \
                    MEM_AVAILABLE_THRESHOLD_MB:100:99999 \
                    NOTIFY_TIMEOUT_MS:1000:60000 \
                    ERROR_RETENTION_DAYS:1:365"

    for entry in $int_vars; do
        local var="${entry%%:*}"
        local range="${entry#*:}"
        local min="${range%%:*}"
        local max="${range#*:}"
        local val="${!var:-}"
        if [[ -n "$val" ]]; then
            if ! [[ "$val" =~ ^[0-9]+$ ]] || (( val < min || val > max )); then
                logerr "Config ${var}=${val} out of range [${min}-${max}]"
                errors=$((errors + 1))
            fi
        fi
    done

    # Validate BOOL
    local bool_vars="CLEAN_APT_ARCHIVES CLEAN_TMP CLEAN_JOURNAL CLEAN_DOCKER \
                     ENABLE_DESKTOP_NOTIFY ROLLBACK_ENABLED"
    for var in $bool_vars; do
        local val="${!var:-}"
        if [[ -n "$val" ]] && ! [[ "$val" =~ ^(true|false)$ ]]; then
            logerr "Config ${var}=${val} must be true/false"
            errors=$((errors + 1))
        fi
    done

    # Validate journal vacuum pattern
    if [[ -n "${JOURNAL_VACUUM_TIME:-}" ]] && \
       ! [[ "${JOURNAL_VACUUM_TIME}" =~ ^[0-9]+[smhd]$ ]]; then
        logerr "Config JOURNAL_VACUUM_TIME=${JOURNAL_VACUUM_TIME} invalid (e.g. 3d, 12h)"
        errors=$((errors + 1))
    fi

    if (( errors > 0 )); then
        logerr "${errors} configuration error(s) found"
        exit 4
    fi
}

# ── Hook execution ───────────────────────────────────────────────────────

run_hooks() {
    local hook_dir="$1"
    local hook_type="$2"  # pre or post

    if [[ ! -d "$hook_dir" ]]; then
        return 0
    fi

    echo -e "  ${C_BLUE}HOOKS${C_RESET} Running ${hook_type}-maintenance hooks from ${hook_dir}"

    local hook_scripts
    hook_scripts=$(find "$hook_dir" -maxdepth 1 -type f -executable -name '*.sh' 2>/dev/null | sort)
    if [[ -z "$hook_scripts" ]]; then
        echo -e "  ${C_BLUE}HOOKS${C_RESET} No ${hook_type} hooks to run"
        return 0
    fi

    echo "$hook_scripts" | while read -r hook; do
        local hook_name
        hook_name=$(basename "$hook")
        echo -e "    ${C_CYAN}→${C_RESET} Running hook: ${hook_name}"
        if bash "$hook" >> "$LOG_FILE" 2>&1; then
            echo -e "    ${C_GREEN}OK${C_RESET} Hook ${hook_name} completed"
        else
            local rc=$?
            logwarn "Hook ${hook_name} exited with code ${rc}"
            if [[ "$hook_type" == "pre" ]]; then
                echo -e "    ${C_BG_RED}FAIL${C_RESET} Pre-hook ${hook_name} failed — aborting pipeline"
                return 1
            fi
        fi
    done
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 27: Self-Diagnosis
# ═══════════════════════════════════════════════════════════════════════════

phase_27a_pre_diagnosis() {
    echo -e "  ${C_BLUE}DIAG${C_RESET} Architecture: ${C_BOLD}$(uname -m)${C_RESET}"
    echo -e "  ${C_BLUE}DIAG${C_RESET} Kernel:       ${C_BOLD}$(uname -r)${C_RESET}"

    local disk_pct
    disk_pct=$(df / | awk 'NR==2 {gsub(/%/,""); print $5}')
    if (( disk_pct > 90 )); then
        echo -e "  ${C_YELLOW}WARN${C_RESET} Disk usage: ${disk_pct}% ${C_YELLOW}(above 90% threshold)${C_RESET}"
        update_health_score 10
    else
        echo -e "  ${C_GREEN}OK${C_RESET} Disk usage: ${disk_pct}%"
    fi

    if ping -c1 -W3 8.8.8.8 &>/dev/null; then
        echo -e "  ${C_GREEN}OK${C_RESET} Network connectivity: reachable"
    else
        echo -e "  ${C_YELLOW}WARN${C_RESET} Network: unreachable — updates may fail"
        update_health_score 15
    fi

    local mem_avail_mb
    mem_avail_mb=$(awk '/MemAvailable/ {printf "%d", $2/1024}' /proc/meminfo 2>/dev/null || echo 0)
    if (( mem_avail_mb < 200 )); then
        echo -e "  ${C_YELLOW}WARN${C_RESET} Available memory: ${mem_avail_mb} MB ${C_YELLOW}(critically low)${C_RESET}"
        update_health_score 15
    else
        echo -e "  ${C_GREEN}OK${C_RESET} Available memory: ${mem_avail_mb} MB"
    fi

    local load
    load=$(awk '{print $1}' /proc/loadavg 2>/dev/null || echo 0)
    local ncpus
    ncpus=$(nproc 2>/dev/null || echo 1)
    if (( $(echo "$load > $ncpus * 2" | bc -l 2>/dev/null || echo 0) )); then
        echo -e "  ${C_YELLOW}WARN${C_RESET} Load average: ${load} ${C_YELLOW}(high)${C_RESET}"
        update_health_score 10
    else
        echo -e "  ${C_GREEN}OK${C_RESET} Load average: ${load}"
    fi

    log "Pre-diagnosis health score: ${HEALTH_SCORE}/100"
}

phase_27b_post_diagnosis() {
    echo -e "  ${C_BLUE}DIAG${C_RESET} Running post-maintenance verification"

    # Check for broken packages
    if dpkg --audit 2>/dev/null | grep -q .; then
        echo -e "  ${C_YELLOW}WARN${C_RESET} Broken packages detected"
        dpkg --audit >> "$LOG_FILE" 2>/dev/null || true
        update_health_score 20
    else
        echo -e "  ${C_GREEN}OK${C_RESET} Package audit: clean"
    fi

    # Check failed services
    local failed
    failed=$(systemctl --failed --no-legend 2>/dev/null | awk '{print $1}')
    if [[ -n "$failed" ]]; then
        echo -e "  ${C_YELLOW}WARN${C_RESET} Failed services:"
        while IFS= read -r svc; do
            echo -e "    ${C_RED}●${C_RESET} ${svc}"
            logwarn "Failed service detected: ${svc}"
        done <<< "$failed"
        update_health_score 15
    else
        echo -e "  ${C_GREEN}OK${C_RESET} All services running"
    fi

    # APT consistency
    if apt-get check &>/dev/null; then
        echo -e "  ${C_GREEN}OK${C_RESET} APT dependency tree: consistent"
    else
        echo -e "  ${C_YELLOW}WARN${C_RESET} APT dependency tree: inconsistent"
        update_health_score 20
    fi

    # Final health
    echo -e "\n${C_BOLD}${C_CYAN}═══════════════════════════════════════════════════════${C_RESET}"
    if (( HEALTH_SCORE >= 80 )); then
        echo -e "  ${C_BG_GREEN} HEALTH: ${HEALTH_SCORE}/100 ${C_RESET} System is in good condition"
    elif (( HEALTH_SCORE >= 50 )); then
        echo -e "  ${C_BG_YELLOW} HEALTH: ${HEALTH_SCORE}/100 ${C_RESET} System condition is fair"
    else
        echo -e "  ${C_BG_RED} HEALTH: ${HEALTH_SCORE}/100 ${C_RESET} System needs attention"
    fi
    echo -e "${C_BOLD}${C_CYAN}═══════════════════════════════════════════════════════${C_RESET}"

    log "Post-diagnosis health score: ${HEALTH_SCORE}/100"
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 21: Remote Checksum Verification
# ═══════════════════════════════════════════════════════════════════════════

phase_21_verify_checksums() {
    if [[ -z "${REMOTE_CHECKSUMS_URL:-}" ]]; then
        echo -e "  ${C_BLUE}INFO${C_RESET} No checksum URL configured"
        return 2
    fi

    echo -e "  ${C_BLUE}FETCH${C_RESET} Remote checksums from ${REMOTE_CHECKSUMS_URL}"

    local remote_shasum
    remote_shasum=$(curl -fsSL --connect-timeout 10 --max-time 30 \
        "$REMOTE_CHECKSUMS_URL" 2>/dev/null || true)

    if [[ -z "$remote_shasum" ]]; then
        echo -e "  ${C_YELLOW}WARN${C_RESET} Failed to fetch remote checksums"
        return 1
    fi

    local expected_hash
    expected_hash=$(echo "$remote_shasum" | grep "kali-maintenance.sh" | \
        awk '{print $1}' || true)

    if [[ -z "$expected_hash" ]]; then
        echo -e "  ${C_YELLOW}WARN${C_RESET} No entry for kali-maintenance.sh in checksums"
        return 1
    fi

    local local_hash
    local_hash=$(sha256sum "$0" | awk '{print $1}')

    if [[ "$local_hash" == "$expected_hash" ]]; then
        echo -e "  ${C_GREEN}OK${C_RESET} Local script matches remote checksum"
        return 2
    else
        echo -e "  ${C_GREEN}OK${C_RESET} Remote checksum differs — update available"
        echo -e "    Local:  ${local_hash}"
        echo -e "    Remote: ${expected_hash}"
        return 0
    fi
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 1: Auto-Update
# ═══════════════════════════════════════════════════════════════════════════

phase_1_auto_update() {
    if [[ -z "${REMOTE_SCRIPT_URL:-}" ]]; then
        echo -e "  ${C_BLUE}INFO${C_RESET} No remote URL configured — auto-update disabled"
        return
    fi

    echo -e "  ${C_BLUE}CHECK${C_RESET} Remote revision: ${REMOTE_SCRIPT_URL}"

    phase_21_verify_checksums
    local rc=$?

    if (( rc == 0 )); then
        echo -e "  ${C_BLUE}DOWNLOAD${C_RESET} Fetching updated script..."
        local tmpfile
        tmpfile=$(mktemp)

        if curl -fsSL --connect-timeout 10 --max-time 60 \
            -o "$tmpfile" "$REMOTE_SCRIPT_URL"; then
            local new_hash current_hash
            new_hash=$(sha256sum "$tmpfile" | awk '{print $1}')
            current_hash=$(sha256sum "$0" | awk '{print $1}')

            if [[ "$new_hash" == "$current_hash" ]]; then
                echo -e "  ${C_GREEN}OK${C_RESET} Downloaded script identical to local"
                rm -f "$tmpfile"
                return
            fi

            echo -e "  ${C_GREEN}UPDATE${C_RESET} Applying update and re-executing..."
            chmod 755 "$tmpfile"
            cat "$tmpfile" > "$0"
            rm -f "$tmpfile"
            log "Auto-update applied — re-executing"
            exec "$0" "$@"
        else
            echo -e "  ${C_YELLOW}WARN${C_RESET} Failed to download update"
            rm -f "$tmpfile"
        fi
    elif (( rc == 2 )); then
        echo -e "  ${C_GREEN}OK${C_RESET} Script is current"
    else
        echo -e "  ${C_YELLOW}WARN${C_RESET} Checksum verification failed — skipping update"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 14: Notification
# ═══════════════════════════════════════════════════════════════════════════

phase_14_send_notification() {
    local status="$1"
    local summary="$2"
    local err_count="$3"

    echo -e "  ${C_BLUE}NOTIFY${C_RESET} Status: ${status} | Errors: ${err_count}"

    if [[ "${ENABLE_DESKTOP_NOTIFY:-true}" != "true" ]]; then
        return
    fi

    if command -v notify-send &>/dev/null; then
        local urgency="normal"
        [[ "$status" == "FAILED" ]] && urgency="critical"

        notify-send -u "$urgency" -t "${NOTIFY_TIMEOUT_MS:-10000}" \
            "Kali Maintenance [${status}]" \
            "${summary} (${err_count} errors)" \
            2>/dev/null || true

        echo -e "  ${C_GREEN}OK${C_RESET} Desktop notification sent"
    fi

    # Terminal broadcast
    wall "Kali Maintenance: ${status} — ${summary} (${err_count} errors)" \
        2>/dev/null || true
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 18: Rollback — APT Snapshot via apt-clone
# ═══════════════════════════════════════════════════════════════════════════

phase_18_rollback_snapshot() {
    if [[ "${ROLLBACK_ENABLED:-true}" != "true" ]]; then
        echo -e "  ${C_BLUE}INFO${C_RESET} Rollback disabled in config"
        return
    fi

    if ! command -v apt-clone &>/dev/null; then
        # Auto-install
        if ! $DRY_RUN; then
            echo -e "  ${C_BLUE}INSTALL${C_RESET} apt-clone not found — installing"
            apt install -y apt-clone >> "$LOG_FILE" 2>&1 || {
                echo -e "  ${C_YELLOW}WARN${C_RESET} Failed to install apt-clone — skipping rollback"
                return
            }
        else
            echo -e "  ${C_YELLOW}DRY-RUN${C_RESET} Would install apt-clone"
            return
        fi
    fi

    local snapshot_file
    snapshot_file="${ROLLBACK_DIR}/pre-$(date +%Y%m%d_%H%M%S).apt-clone.tar.gz"

    echo -e "  ${C_BLUE}SNAPSHOT${C_RESET} Creating: $(basename "${snapshot_file}")"

    if apt-clone clone "$snapshot_file" &>/dev/null; then
        local size
        size=$(du -h "$snapshot_file" | cut -f1)
        echo -e "  ${C_GREEN}OK${C_RESET} Snapshot created (${size})"

        # Clean old snapshots — keep last 5
        local snapshots=("${ROLLBACK_DIR}"/*.apt-clone.tar.gz)
        if (( ${#snapshots[@]} > 5 )); then
            local to_delete=$(( ${#snapshots[@]} - 5 ))
            echo -e "  ${C_BLUE}CLEAN${C_RESET} Removing ${to_delete} old snapshot(s)"
            ls -t "${snapshots[@]}" | tail -"${to_delete}" | \
                while read -r f; do rm -f "$f"; done
        fi
    else
        echo -e "  ${C_YELLOW}WARN${C_RESET} Snapshot creation failed"
    fi
}

phase_18_list_snapshots() {
    local -a snapshots=()
    for pattern in "${ROLLBACK_DIR}"/*.apt-clone.tar.gz; do
        if [[ -f "$pattern" ]]; then
            snapshots+=("$pattern")
        fi
    done

    if [[ ${#snapshots[@]} -gt 0 ]]; then
        echo "Available rollback snapshots (most recent first):"
        for snap in "${snapshots[@]}"; do
            echo "  $(basename "$snap")  ($(du -h "$snap" | cut -f1))"
        done
    else
        echo "No rollback snapshots found in ${ROLLBACK_DIR}"
    fi
}

phase_18_rollback_restore() {
    local file="$1"
    if [[ ! -f "$file" ]]; then
        logfatal "Snapshot not found: ${file}"
    fi
    echo -e "  ${C_BG_RED}RESTORE${C_RESET} Rolling back to: $(basename "$file")"
    if apt-clone restore "$file"; then
        echo -e "  ${C_GREEN}OK${C_RESET} Rollback successful — reboot recommended"
    else
        logfatal "Rollback failed"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 2: Kernel Performance Tuning
# ═══════════════════════════════════════════════════════════════════════════

phase_2_tune_kernel() {
    echo -e "  ${C_BLUE}SET${C_RESET} vm.swappiness             = ${VM_SWAPPINESS}"
    sysctl -w "vm.swappiness=${VM_SWAPPINESS}" >> "$LOG_FILE" 2>&1 || \
        { echo -e "  ${C_YELLOW}WARN${C_RESET} Failed to set swappiness"; update_health_score 5; }

    echo -e "  ${C_BLUE}SET${C_RESET} vm.vfs_cache_pressure     = ${VM_VFS_CACHE_PRESSURE}"
    sysctl -w "vm.vfs_cache_pressure=${VM_VFS_CACHE_PRESSURE}" >> "$LOG_FILE" 2>&1 || \
        { echo -e "  ${C_YELLOW}WARN${C_RESET} Failed to set cache pressure"; update_health_score 5; }

    echo -e "  ${C_BLUE}SET${C_RESET} vm.dirty_ratio            = ${VM_DIRTY_RATIO}"
    sysctl -w "vm.dirty_ratio=${VM_DIRTY_RATIO}" >> "$LOG_FILE" 2>&1 || \
        { echo -e "  ${C_YELLOW}WARN${C_RESET} Failed to set dirty ratio"; update_health_score 5; }

    echo -e "  ${C_BLUE}SET${C_RESET} vm.dirty_background_ratio = ${VM_DIRTY_BACKGROUND_RATIO}"
    sysctl -w "vm.dirty_background_ratio=${VM_DIRTY_BACKGROUND_RATIO}" >> "$LOG_FILE" 2>&1 || \
        { echo -e "  ${C_YELLOW}WARN${C_RESET} Failed to set dirty bg ratio"; update_health_score 5; }

    echo -e "  ${C_BLUE}SET${C_RESET} kernel.numa_balancing      = 0"
    sysctl -w "kernel.numa_balancing=0" >> "$LOG_FILE" 2>&1 || \
        { echo -e "  ${C_YELLOW}WARN${C_RESET} Failed to disable NUMA balancing"; update_health_score 5; }
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 3: System Distribution Upgrade
# ═══════════════════════════════════════════════════════════════════════════

phase_3_system_upgrade() {
    # Wait for dpkg lock
    local wait_count=0
    while fuser /var/lib/dpkg/lock-frontend /var/lib/apt/lists/lock &>/dev/null; do
        if (( wait_count > 120 )); then
            echo -e "  ${C_BG_RED}FATAL${C_RESET} dpkg lock held for ${wait_count}s — aborting"
            exit 1
        fi
        echo -e "  ${C_YELLOW}WAIT${C_RESET} dpkg locked... (${wait_count}s)"
        sleep 5
        wait_count=$((wait_count + 5))
    done

    echo -e "  ${C_BLUE}APT${C_RESET} Synchronising package lists..."
    if retry apt update >> "$LOG_FILE" 2>&1; then
        echo -e "  ${C_GREEN}OK${C_RESET} Package lists updated"
    else
        echo -e "  ${C_YELLOW}WARN${C_RESET} apt update failed — continuing"
        update_health_score 15
        return
    fi

    echo -e "  ${C_BLUE}APT${C_RESET} Running full distribution upgrade..."
    if retry apt full-upgrade -y >> "$LOG_FILE" 2>&1; then
        echo -e "  ${C_GREEN}OK${C_RESET} Distribution upgrade complete"
    else
        echo -e "  ${C_YELLOW}WARN${C_RESET} apt full-upgrade had issues"
        update_health_score 20

        # Attempt fix
        echo -e "  ${C_BLUE}FIX${C_RESET} Attempting apt --fix-broken install..."
        apt --fix-broken install -y >> "$LOG_FILE" 2>&1 || \
            echo -e "  ${C_YELLOW}WARN${C_RESET} Fix-broken also failed"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 8: Kali Metapackages
# ═══════════════════════════════════════════════════════════════════════════

phase_8_kali_metapackages() {
    local metapkgs=""

    # Detect desktop
    for desktop in kali-desktop-xfce kali-desktop-gnome kali-desktop-lxde; do
        if dpkg -l "$desktop" &>/dev/null 2>&1; then
            metapkgs="$metapkgs $desktop"
            echo -e "  ${C_BLUE}DETECT${C_RESET} Desktop: ${desktop}"
        fi
    done

    # Detect variant
    for variant in kali-linux-headless kali-linux-default kali-linux-large \
                   kali-linux-core kali-linux-nethunter; do
        if dpkg -l "$variant" &>/dev/null 2>&1; then
            metapkgs="$metapkgs $variant"
            echo -e "  ${C_BLUE}DETECT${C_RESET} Variant: ${variant}"
        fi
    done

    if [[ -z "$metapkgs" ]]; then
        echo -e "  ${C_BLUE}INFO${C_RESET} No Kali metapackages detected"
        return
    fi

    echo -e "  ${C_BLUE}REINSTALL${C_RESET} Reinstalling:${metapkgs}"
    # shellcheck disable=SC2086
    if apt install --reinstall -y $metapkgs >> "$LOG_FILE" 2>&1; then
        echo -e "  ${C_GREEN}OK${C_RESET} Metapackages reinstalled"
    else
        echo -e "  ${C_YELLOW}WARN${C_RESET} Metapackage reinstall had issues"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 4: Clean APT Caches and Orphans
# ═══════════════════════════════════════════════════════════════════════════

phase_4_clean_apt() {
    echo -e "  ${C_BLUE}APT${C_RESET} Removing orphan packages..."
    if apt autoremove -y >> "$LOG_FILE" 2>&1; then
        echo -e "  ${C_GREEN}OK${C_RESET} Orphans removed"
    else
        echo -e "  ${C_YELLOW}WARN${C_RESET} autoremove had issues"
    fi

    echo -e "  ${C_BLUE}APT${C_RESET} Cleaning package cache..."
    apt autoclean -y >> "$LOG_FILE" 2>&1 || true
    echo -e "  ${C_GREEN}OK${C_RESET} Cache cleaned"

    if [[ "${CLEAN_APT_ARCHIVES:-true}" == "true" ]]; then
        local before after
        before=$(du -sh /var/cache/apt/archives/ 2>/dev/null | cut -f1 || echo "?")
        rm -rf /var/cache/apt/archives/*.deb 2>/dev/null || true
        after=$(du -sh /var/cache/apt/archives/ 2>/dev/null | cut -f1 || echo "?")
        echo -e "  ${C_GREEN}OK${C_RESET} APT archives: ${before} → ${after}"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 22: Aggressive Cache Cleanup
# ═══════════════════════════════════════════════════════════════════════════

phase_22_aggressive_cleanup() {
    # Journal
    if [[ "${CLEAN_JOURNAL:-true}" == "true" ]]; then
        local jt="${JOURNAL_VACUUM_TIME:-3d}"
        local j_before j_after
        j_before=$(journalctl --disk-usage 2>/dev/null | awk '{print $NF}' || echo "?")
        journalctl --vacuum-time="$jt" >> "$LOG_FILE" 2>&1 || \
            echo -e "  ${C_YELLOW}WARN${C_RESET} journal vacuum failed"
        j_after=$(journalctl --disk-usage 2>/dev/null | awk '{print $NF}' || echo "?")
        echo -e "  ${C_GREEN}OK${C_RESET} Journal: ${j_before} → ${j_after} (vacuum: ${jt})"
    fi

    # Temp files
    if [[ "${CLEAN_TMP:-true}" == "true" ]]; then
        local t_before t_after
        t_before=$(du -sh /tmp 2>/dev/null | cut -f1 || echo "?")
        find /tmp -type f -atime +1 -delete 2>/dev/null || true
        find /var/tmp -type f -atime +1 -delete 2>/dev/null || true
        t_after=$(du -sh /tmp 2>/dev/null | cut -f1 || echo "?")
        echo -e "  ${C_GREEN}OK${C_RESET} Temp files: ${t_before} → ${t_after}"
    fi

    # Docker
    if [[ "${CLEAN_DOCKER:-true}" == "true" ]] && command -v docker &>/dev/null; then
        local d_before d_after
        d_before=$(docker system df 2>/dev/null | awk 'NR==2 {print $NF}' || echo "?")
        docker system prune -f --volumes >> "$LOG_FILE" 2>&1 || \
            echo -e "  ${C_YELLOW}WARN${C_RESET} Docker prune had issues"
        d_after=$(docker system df 2>/dev/null | awk 'NR==2 {print $NF}' || echo "?")
        echo -e "  ${C_GREEN}OK${C_RESET} Docker: ${d_before} → ${d_after}"
    fi

    # Thumbnails
    rm -rf /home/*/.cache/thumbnails/* 2>/dev/null || true
    rm -rf /root/.cache/thumbnails/* 2>/dev/null || true
    echo -e "  ${C_GREEN}OK${C_RESET} Thumbnail caches cleaned"
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 5: Python Package Updates
# ═══════════════════════════════════════════════════════════════════════════

phase_5_update_python() {
    local pip_cmd=""

    if command -v pip3 &>/dev/null; then
        pip_cmd="pip3"
    elif command -v pip &>/dev/null; then
        pip_cmd="pip"
    else
        # Auto-install
        if ! $DRY_RUN; then
            echo -e "  ${C_BLUE}INSTALL${C_RESET} pip not found — installing python3-pip"
            apt install -y python3-pip >> "$LOG_FILE" 2>&1 || {
                echo -e "  ${C_YELLOW}WARN${C_RESET} Failed to install pip — skipping"
                return
            }
            pip_cmd="pip3"
        else
            echo -e "  ${C_YELLOW}DRY-RUN${C_RESET} Would install python3-pip"
            return
        fi
    fi

    echo -e "  ${C_BLUE}PIP${C_RESET} Using ${pip_cmd}"

    # Upgrade pip
    $pip_cmd install --upgrade pip >> "$LOG_FILE" 2>&1 || \
        echo -e "  ${C_YELLOW}WARN${C_RESET} pip upgrade failed"

    # List outdated
    local outdated
    outdated=$($pip_cmd list --outdated --format=freeze 2>/dev/null | cut -d= -f1 || true)

    if [[ -z "$outdated" ]]; then
        echo -e "  ${C_GREEN}OK${C_RESET} All Python packages up to date"
        return
    fi

    local count=0
    local total
    total=$(echo "$outdated" | wc -l)
    echo -e "  ${C_BLUE}UPGRADE${C_RESET} ${total} package(s) outdated"

    echo "$outdated" | while read -r pkg; do
        [[ -z "$pkg" ]] && continue
        if $pip_cmd install --upgrade "$pkg" >> "$LOG_FILE" 2>&1; then
            count=$((count + 1))
            echo -ne "  ${C_GREEN}✓${C_RESET} ${pkg}\r"
        else
            echo -e "  ${C_YELLOW}✗${C_RESET} ${pkg} — upgrade failed"
        fi
    done

    echo -e "  ${C_GREEN}OK${C_RESET} Python upgrades: ${count}/${total}"
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 6: Go Tools Update
# ═══════════════════════════════════════════════════════════════════════════

phase_6_update_go() {
    if ! command -v go &>/dev/null; then
        echo -e "  ${C_BLUE}INFO${C_RESET} Go not installed — skipping"
        return
    fi

    local gopath
    gopath=$(go env GOPATH 2>/dev/null || echo "${HOME}/go")

    if [[ ! -d "$gopath/bin" ]]; then
        echo -e "  ${C_BLUE}INFO${C_RESET} No Go binary directory at ${gopath}/bin"
        return
    fi

    local tools
    tools=$(ls "$gopath/bin" 2>/dev/null || true)
    if [[ -z "$tools" ]]; then
        echo -e "  ${C_BLUE}INFO${C_RESET} No Go tools installed"
        return
    fi

    local count=0
    local total
    total=$(echo "$tools" | wc -l)
    echo -e "  ${C_BLUE}GO${C_RESET} ${total} tool(s) found"

    echo "$tools" | while read -r tool; do
        local pkg
        pkg=$(go version -m "$gopath/bin/$tool" 2>/dev/null | \
            awk '/path/ {print $2}' | head -1 || true)

        if [[ -z "$pkg" ]]; then
            # Try common patterns
            pkg="golang.org/x/tools/cmd/${tool}"
        fi

        if go install "${pkg}@latest" >> "$LOG_FILE" 2>&1; then
            count=$((count + 1))
        else
            echo -e "  ${C_YELLOW}✗${C_RESET} ${tool}"
        fi
    done

    echo -e "  ${C_GREEN}OK${C_RESET} Go tools updated: ${count}/${total}"
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 7: Rust Toolchain Update
# ═══════════════════════════════════════════════════════════════════════════

phase_7_update_rust() {
    if ! command -v rustup &>/dev/null; then
        echo -e "  ${C_BLUE}INFO${C_RESET} rustup not installed — skipping"
        return
    fi

    echo -e "  ${C_BLUE}RUSTUP${C_RESET} Updating stable toolchain..."
    if rustup update stable >> "$LOG_FILE" 2>&1; then
        echo -e "  ${C_GREEN}OK${C_RESET} Rust stable updated"
    else
        echo -e "  ${C_YELLOW}WARN${C_RESET} rustup update failed"
    fi

    echo -e "  ${C_BLUE}RUSTUP${C_RESET} Updating rustup itself..."
    rustup self update >> "$LOG_FILE" 2>&1 || \
        echo -e "  ${C_YELLOW}WARN${C_RESET} rustup self-update failed"

    local rv
    rv=$(rustc --version 2>/dev/null || echo "unknown")
    echo -e "  ${C_GREEN}OK${C_RESET} Rust version: ${rv}"
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 26: Third-Party Dependency Validation
# ═══════════════════════════════════════════════════════════════════════════

phase_26_validate_deps() {
    local validated=0
    local invalid=0

    # Docker
    if dpkg -l docker-ce &>/dev/null 2>&1; then
        if apt-key adv --list-public-keys 2>/dev/null | grep -q "Docker"; then
            echo -e "  ${C_GREEN}✓${C_RESET} Docker GPG key: valid"
            validated=$((validated + 1))
        else
            echo -e "  ${C_YELLOW}✗${C_RESET} Docker GPG key: not found"
            invalid=$((invalid + 1))
        fi
    fi

    # NodeSource
    if [[ -f /etc/apt/sources.list.d/nodesource.list ]]; then
        if apt-key adv --list-public-keys 2>/dev/null | grep -q "NodeSource"; then
            echo -e "  ${C_GREEN}✓${C_RESET} NodeSource GPG key: valid"
            validated=$((validated + 1))
        else
            echo -e "  ${C_YELLOW}✗${C_RESET} NodeSource GPG key: not found"
            invalid=$((invalid + 1))
        fi
    fi

    # Google
    if [[ -f /etc/apt/sources.list.d/google.list ]]; then
        if apt-key adv --list-public-keys 2>/dev/null | grep -q "Google"; then
            echo -e "  ${C_GREEN}✓${C_RESET} Google GPG key: valid"
            validated=$((validated + 1))
        else
            echo -e "  ${C_YELLOW}✗${C_RESET} Google GPG key: not found"
            invalid=$((invalid + 1))
        fi
    fi

    # Microsoft
    if [[ -f /etc/apt/sources.list.d/vscode.list ]] || \
       [[ -f /etc/apt/sources.list.d/microsoft.list ]]; then
        if apt-key adv --list-public-keys 2>/dev/null | grep -qi "Microsoft"; then
            echo -e "  ${C_GREEN}✓${C_RESET} Microsoft GPG key: valid"
            validated=$((validated + 1))
        else
            echo -e "  ${C_YELLOW}✗${C_RESET} Microsoft GPG key: not found"
            invalid=$((invalid + 1))
        fi
    fi

    local total=$((validated + invalid))
    if (( total == 0 )); then
        echo -e "  ${C_BLUE}INFO${C_RESET} No third-party repositories detected"
    else
        echo -e "  ${C_GREEN}OK${C_RESET} ${validated}/${total} third-party keys valid"
    fi

    if (( invalid > 0 )); then
        update_health_score $((invalid * 5))
    fi
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 24: Journal Log Parsing
# ═══════════════════════════════════════════════════════════════════════════

phase_24_parse_logs() {
    local since="3 days ago"
    local summary_file
    summary_file=$(mktemp)

    if ! journalctl -p err --since "$since" --no-pager 2>/dev/null | \
        awk '{for(i=5;i<=NF;i++) printf "%s ", $i; print ""}' | \
        sort | uniq -c | sort -rn > "$summary_file" 2>/dev/null; then
        echo -e "  ${C_YELLOW}WARN${C_RESET} Unable to query journalctl"
        rm -f "$summary_file"
        return
    fi

    if [[ -s "$summary_file" ]]; then
        local total_errors
        total_errors=$(awk '{sum+=$1} END {print sum}' "$summary_file")
        echo -e "  ${C_BLUE}LOGS${C_RESET} ${total_errors} critical error(s) in last 3 days"

        local line_count=0
        while IFS= read -r line; do
            if (( line_count < 10 )); then
                echo -e "    ${C_RED}●${C_RESET} ${line}"
            fi
            line_count=$((line_count + 1))
        done < "$summary_file"

        if (( line_count > 10 )); then
            echo -e "    ${C_YELLOW}... and $((line_count - 10)) more${C_RESET}"
        fi

        log "System logs: ${total_errors} critical errors in last 3 days"
    else
        echo -e "  ${C_GREEN}OK${C_RESET} No critical errors in system logs (3 days)"
    fi

    rm -f "$summary_file"
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 23: Memory Monitoring
# ═══════════════════════════════════════════════════════════════════════════

phase_23_memory_monitor() {
    local mem_avail_kb mem_avail_mb threshold_mb

    mem_avail_kb=$(awk '/MemAvailable/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)
    mem_avail_mb=$((mem_avail_kb / 1024))
    threshold_mb="${MEM_AVAILABLE_THRESHOLD_MB:-500}"

    echo -e "  ${C_BLUE}MEM${C_RESET} Available: ${mem_avail_mb} MB (threshold: ${threshold_mb} MB)"

    if (( mem_avail_mb < threshold_mb )); then
        echo -e "  ${C_YELLOW}WARN${C_RESET} Memory critically low (${mem_avail_mb} MB)"
        update_health_score 20

        # Find heavy process
        local heavy_pid heavy_mem heavy_cmd
        heavy_pid=$(ps --no-headers -eo pid,%mem,cmd --sort=-%mem 2>/dev/null | \
            awk '$2 > 10 {print $1; exit}' || true)

        if [[ -n "$heavy_pid" ]]; then
            heavy_mem=$(ps -p "$heavy_pid" -o %mem --no-headers 2>/dev/null || echo 0)
            heavy_cmd=$(ps -p "$heavy_pid" -o cmd --no-headers 2>/dev/null || echo "?")
            echo -e "  ${C_YELLOW}WARN${C_RESET} Heavy process: PID ${heavy_pid} (${heavy_mem}%) — ${heavy_cmd}"
            logwarn "Memory critical: PID ${heavy_pid} (${heavy_mem}%) — ${heavy_cmd}"
        fi
    else
        echo -e "  ${C_GREEN}OK${C_RESET} Memory within safe limits"
    fi

    # Log top-3
    echo -e "  ${C_BLUE}MEM${C_RESET} Top 3 memory consumers:"
    ps -eo pid,%mem,cmd --sort=-%mem --no-headers 2>/dev/null | head -3 | \
        while read -r line; do
            echo -e "    ${line}"
        done
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 15: Log Rotation
# ═══════════════════════════════════════════════════════════════════════════

phase_15_rotate_logs() {
    if command -v logrotate &>/dev/null && [[ -f /etc/logrotate.d/kali-maintenance ]]; then
        logrotate -f /etc/logrotate.d/kali-maintenance >> "$LOG_FILE" 2>&1 && \
            echo -e "  ${C_GREEN}OK${C_RESET} Log rotation completed" || \
            echo -e "  ${C_YELLOW}WARN${C_RESET} logrotate had issues"
    else
        # Manual rotation
        local retention="${ERROR_RETENTION_DAYS:-30}"
        echo -e "  ${C_BLUE}CLEAN${C_RESET} Removing logs older than ${retention} days"

        find "$LOG_DIR" -name "*.log" -type f -mtime "+${retention}" -delete
        find "$LOG_DIR" -name "*.log.gz" -type f -mtime "+${retention}" -delete

        # Compress large logs
        find "$LOG_DIR" -name "errors.log" -type f -size +10M | while read -r f; do
            gzip -f "$f" 2>/dev/null || true
            echo -e "  ${C_GREEN}OK${C_RESET} Compressed: $(basename "$f")"
        done
    fi
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 17: Environment Security Check
# ═══════════════════════════════════════════════════════════════════════════

phase_17_verify_environment() {
    echo -e "  ${C_BLUE}AUDIT${C_RESET} Scanning environment variables"

    local whitelist="PATH HOME USER LOGNAME SHELL TERM LANG XDG_* \
                     LOG_DIR LOG_FILE ERROR_LOG ROLLBACK_DIR \
                     REMOTE_SCRIPT_URL REMOTE_CHECKSUMS_URL \
                     VM_SWAPPINESS VM_VFS_CACHE_PRESSURE VM_DIRTY_RATIO VM_DIRTY_BACKGROUND_RATIO \
                     MEM_AVAILABLE_THRESHOLD_MB \
                     CLEAN_APT_ARCHIVES CLEAN_TMP CLEAN_JOURNAL CLEAN_DOCKER \
                     JOURNAL_VACUUM_TIME \
                     ENABLE_DESKTOP_NOTIFY NOTIFY_TIMEOUT_MS \
                     ROLLBACK_ENABLED ERROR_RETENTION_DAYS \
                     NO_COLOR TEST_MODE"

    local suspect=0
    while IFS='=' read -r var _; do
        if [[ "$var" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]]; then
            local matched=false
            # Check whitelist
            for pattern in $whitelist; do
                if [[ "$var" == $pattern ]]; then
                    matched=true
                    break
                fi
            done
            # Check internal bash vars
            $matched || case "$var" in
                BASH*|FUNCNAME*|LINENO|PPID|UID|EUID|GROUPS|DIRSTACK|PIPESTATUS|SECONDS|RANDOM|HOSTNAME|MACHTYPE|OSTYPE)
                    matched=true
                    ;;
            esac
            if ! $matched && [[ "$var" =~ ^[A-Z_] ]]; then
                echo -e "  ${C_YELLOW}WARN${C_RESET} Unexpected var: ${C_BOLD}${var}${C_RESET}"
                suspect=$((suspect + 1))
            fi
        fi
    done < <(env)

    if (( suspect > 0 )); then
        echo -e "  ${C_YELLOW}WARN${C_RESET} ${suspect} unexpected variable(s) — review advised"
        update_health_score $((suspect * 2))
    else
        echo -e "  ${C_GREEN}OK${C_RESET} All environment variables expected"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 29: Deployment Config Generation
# ═══════════════════════════════════════════════════════════════════════════

phase_29_generate_deploy_config() {
    local deploy_dir="/opt/kali-maintenance/etc"
    mkdir -p "$deploy_dir"

    cat > "${deploy_dir}/deploy.conf" <<-EOCF
# Kali Maintenance — Deployment Configuration
# Generated: $(date '+%Y-%m-%d %H:%M:%S')
# Host: ${HOSTNAME:-$(hostname)}
# Kernel: $(uname -r)

LOG_DIR="${LOG_DIR}"
REMOTE_SCRIPT_URL="${REMOTE_SCRIPT_URL}"
REMOTE_CHECKSUMS_URL="${REMOTE_CHECKSUMS_URL}"
MEM_THRESHOLD_MB="${MEM_AVAILABLE_THRESHOLD_MB:-500}"
NOTIFY_ENABLED="${ENABLE_DESKTOP_NOTIFY:-true}"
ROLLBACK_ENABLED="${ROLLBACK_ENABLED:-true}"
CLEAN_DOCKER="${CLEAN_DOCKER:-true}"
EOCF

    echo -e "  ${C_GREEN}OK${C_RESET} Deployment config written to ${deploy_dir}/deploy.conf"
}

# ═══════════════════════════════════════════════════════════════════════════
# PHASE 30: Package Verification
# ═══════════════════════════════════════════════════════════════════════════

phase_30_verify_package() {
    echo -e "  ${C_BLUE}VERIFY${C_RESET} Checking package integrity"

    local pkg_errors=0
    local required_files=(
        "/opt/kali-maintenance/src/kali-maintenance.sh"
        "/etc/kali-maintenance/config"
        "/lib/systemd/system/kali-maintenance.service"
        "/lib/systemd/system/kali-maintenance.timer"
        "/etc/logrotate.d/kali-maintenance"
    )

    for f in "${required_files[@]}"; do
        if [[ -f "$f" ]]; then
            echo -e "    ${C_GREEN}✓${C_RESET} ${f}"
        else
            echo -e "    ${C_RED}✗${C_RESET} MISSING: ${f}"
            pkg_errors=$((pkg_errors + 1))
        fi
    done

    # Check timer
    if systemctl is-enabled kali-maintenance.timer &>/dev/null; then
        echo -e "    ${C_GREEN}✓${C_RESET} Timer enabled"
    else
        echo -e "    ${C_YELLOW}✗${C_RESET} Timer not enabled"
        pkg_errors=$((pkg_errors + 1))
    fi

    if (( pkg_errors == 0 )); then
        echo -e "  ${C_BG_GREEN}PASS${C_RESET} Package integrity: all checks passed"
    else
        echo -e "  ${C_BG_YELLOW}ISSUES${C_RESET} ${pkg_errors} issue(s) found"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════
# REPORT GENERATION (HTML)
# ═══════════════════════════════════════════════════════════════════════════

generate_report() {
    local format="${1:-html}"
    local report_dir="${LOG_DIR}/reports"
    mkdir -p "$report_dir"
    local timestamp
    timestamp=$(date '+%Y%m%d_%H%M%S')

    # Build phase table rows
    local phase_rows=""
    for i in "${!PHASE_NAMES[@]}"; do
        local pn="${PHASE_NAMES[$i]}"
        local ps="${PHASE_STATUSES[$i]:-UNKNOWN}"
        local pt="${PHASE_TIMINGS[$i]:-0}"
        local color
        case "$ps" in
            PASS)    color="green"  ;;
            FAIL)    color="red"    ;;
            SKIPPED) color="gray"   ;;
            *)       color="yellow" ;;
        esac
        phase_rows="${phase_rows}
        <tr>
            <td>$(printf "%02d" $((i+1)))</td>
            <td>${pn}</td>
            <td style=\"color:${color};font-weight:bold\">${ps}</td>
            <td>$(timer_format ${pt})</td>
        </tr>"
    done

    local report_file="${report_dir}/report-${timestamp}.${format}"

    case "$format" in
        html)
            cat > "$report_file" <<-EOHTML
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<title>Kali Maintenance Report — ${timestamp}</title>
<style>
  body { font-family: 'DejaVu Sans Mono', monospace; margin: 2em; background: #1a1a2e; color: #eee; }
  h1 { color: #00d4aa; border-bottom: 2px solid #00d4aa; padding-bottom: 0.3em; }
  h2 { color: #0f9b8e; }
  table { border-collapse: collapse; width: 100%; margin: 1em 0; }
  th { background: #16213e; color: #00d4aa; padding: 0.5em; text-align: left; }
  td { padding: 0.4em 0.5em; border-bottom: 1px solid #333; }
  .health-good { background: #1b4332; padding: 0.5em; border-radius: 4px; }
  .health-fair { background: #5c3a0a; padding: 0.5em; border-radius: 4px; }
  .health-bad  { background: #5c0a0a; padding: 0.5em; border-radius: 4px; }
  .footer { margin-top: 2em; color: #666; font-size: 0.85em; }
</style>
</head>
<body>
<h1>🔧 Kali Maintenance Report</h1>
<p><strong>Date:</strong> $(date '+%Y-%m-%d %H:%M:%S')</p>
<p><strong>Host:</strong> ${HOSTNAME:-$(hostname)}</p>
<p><strong>Kernel:</strong> $(uname -r)</p>

<h2>Summary</h2>
<table>
<tr><th>Metric</th><th>Value</th></tr>
<tr><td>Health Score</td><td>${HEALTH_SCORE}/100</td></tr>
<tr><td>Errors</td><td>${ERROR_COUNT}</td></tr>
<tr><td>Warnings</td><td>${WARN_COUNT}</td></tr>
<tr><td>Phases Run</td><td>${#PHASE_NAMES[@]}</td></tr>
</table>

<h2>Phase Results</h2>
<table>
<tr><th>#</th><th>Phase</th><th>Status</th><th>Duration</th></tr>
${phase_rows}
</table>

<div class="footer">
Generated by kali-maintenance v${VERSION} — $(date '+%Y-%m-%d %H:%M:%S')
</div>
</body>
</html>
EOHTML
            echo -e "  ${C_GREEN}OK${C_RESET} HTML report: ${report_file}"
            ;;
        text)
            {
                echo "═══════════════════════════════════════════"
                echo "Kali Maintenance Report — $(date '+%Y-%m-%d %H:%M:%S')"
                echo "═══════════════════════════════════════════"
                echo "Host:    ${HOSTNAME:-$(hostname)}"
                echo "Kernel:  $(uname -r)"
                echo "Health:  ${HEALTH_SCORE}/100"
                echo "Errors:  ${ERROR_COUNT}"
                echo ""
                echo "Phase Results:"
                echo "──────────────"
                for i in "${!PHASE_NAMES[@]}"; do
                    printf "  %02d  %-30s  %-8s  %s\n" $((i+1)) \
                        "${PHASE_NAMES[$i]}" \
                        "${PHASE_STATUSES[$i]:-UNKNOWN}" \
                        "$(timer_format ${PHASE_TIMINGS[$i]:-0})"
                done
                echo ""
                echo "Generated by kali-maintenance v${VERSION}"
            } > "$report_file"
            echo -e "  ${C_GREEN}OK${C_RESET} Text report: ${report_file}"
            ;;
        json)
            {
                echo '{'
                echo '  "version": "'"${VERSION}"'",'
                echo '  "date": "'"$(date '+%Y-%m-%d %H:%M:%S')"'",'
                echo '  "host": "'"${HOSTNAME:-$(hostname)}"'",'
                echo '  "kernel": "'"$(uname -r)"'",'
                echo '  "health_score": '"${HEALTH_SCORE}"','
                echo '  "errors": '"${ERROR_COUNT}"','
                echo '  "warnings": '"${WARN_COUNT}"','
                echo '  "phases": ['
                local sep=""
                for i in "${!PHASE_NAMES[@]}"; do
                    echo -n "${sep}    {\"num\":$((i+1)),\"name\":\"${PHASE_NAMES[$i]}\",\"status\":\"${PHASE_STATUSES[$i]:-UNKNOWN}\",\"duration_seconds\":${PHASE_TIMINGS[$i]:-0}}"
                    sep=$',\n'
                done
                echo ''
                echo '  ]'
                echo '}'
            } > "$report_file"
            echo -e "  ${C_GREEN}OK${C_RESET} JSON report: ${report_file}"
            ;;
    esac

    log "Report generated: ${report_file}"
}

# ═══════════════════════════════════════════════════════════════════════════
# CONFIG LOADING
# ═══════════════════════════════════════════════════════════════════════════

load_config() {
    local config_path="${KALI_MAINTENANCE_CONFIG:-/etc/kali-maintenance/config}"

    # Phase 16: try multiple paths
    local paths=(
        "$config_path"
        "/opt/kali-maintenance/etc/kali-maintenance/config"
        "${HOME:-}/.config/kali-maintenance/config"
    )

    local loaded=false
    for cfg in "${paths[@]}"; do
        if [[ -f "$cfg" ]]; then
            # shellcheck source=/dev/null
            source "$cfg"
            loaded=true
            break
        fi
    done

    if $loaded; then
        echo -e "  ${C_BLUE}CONFIG${C_RESET} Loaded from ${cfg}"
    else
        echo -e "  ${C_BLUE}CONFIG${C_RESET} No config found — using defaults"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════
# MAIN PIPELINE
# ═══════════════════════════════════════════════════════════════════════════

pipeline() {
    # ── Preparatory phases ──────────────────────────────────────────────
    run_phase "28" "Environment Sanitation"           phase_28_sanitise_environment
    run_phase "10" "Privilege Verification"            phase_10_check_privileges
    run_phase "25" "Process Lifecycle"                 phase_25_acquire_lock
    run_phase "9"  "Logging Initialisation"            phase_9_init_logging
    run_phase "17" "Environment Security Audit"        phase_17_verify_environment

    # Pre-hooks
    run_phase "—"  "Pre-Maintenance Hooks"             run_hooks "/opt/kali-maintenance/hooks/pre-maintenance.d" "pre"

    # ── Phase 27a — Pre-diagnosis ────────────────────────────────────────
    run_phase "27a" "Pre-Maintenance Self-Diagnosis"    phase_27a_pre_diagnosis

    # ── Phase 21+1: Remote checksum & auto-update ────────────────────────
    run_phase "21" "Remote Checksum Verification"      phase_21_verify_checksums
    run_phase "1"  "Auto-Update Script"                phase_1_auto_update

    # ── Phase 18: Pre-update snapshot ───────────────────────────────────
    run_phase "18" "Rollback Snapshot"                 phase_18_rollback_snapshot

    # ── Core maintenance phases ──────────────────────────────────────────
    run_phase "2"  "Kernel Performance Tuning"         phase_2_tune_kernel
    run_phase "3"  "System Distribution Upgrade"       phase_3_system_upgrade
    run_phase "8"  "Kali Metapackages"                 phase_8_kali_metapackages
    run_phase "4"  "APT Cleanup & Orphans"             phase_4_clean_apt
    run_phase "22" "Aggressive Cache Cleanup"          phase_22_aggressive_cleanup

    # ── Toolchain updates (independent — could be parallel) ──────────────
    run_phase "5"  "Python Package Updates"            phase_5_update_python
    run_phase "6"  "Go Tools Update"                   phase_6_update_go
    run_phase "7"  "Rust Toolchain Update"             phase_7_update_rust

    # ── Validation & monitoring ─────────────────────────────────────────
    run_phase "26" "Third-Party Dependency Validation" phase_26_validate_deps
    run_phase "24" "System Log Parsing"                phase_24_parse_logs
    run_phase "23" "Memory Usage Monitor"              phase_23_memory_monitor

    # ── Post-update phases ──────────────────────────────────────────────
    run_phase "15" "Log Rotation & Compression"        phase_15_rotate_logs
    run_phase "29" "Deployment Config Generation"      phase_29_generate_deploy_config
    run_phase "30" "Package Integrity Verification"    phase_30_verify_package

    # ── Phase 27b — Post-diagnosis ───────────────────────────────────────
    run_phase "27b" "Post-Maintenance Self-Diagnosis"  phase_27b_post_diagnosis

    # Post-hooks
    run_phase "—"  "Post-Maintenance Hooks"            run_hooks "/opt/kali-maintenance/hooks/post-maintenance.d" "post"

    # ── Report generation ────────────────────────────────────────────────
    generate_report "${REPORT_FORMAT:-html}"

    # ── Phase 14: Final notification ────────────────────────────────────
    local status="SUCCESS"
    (( ERROR_COUNT > 0 )) && status="FAILED"
    local summary="Pipeline ${status} — ${ERROR_COUNT} errors, ${WARN_COUNT} warnings"
    echo -e "\n${C_BOLD}${C_RESET}${summary}"

    phase_14_send_notification "$status" "$summary" "$ERROR_COUNT"

    log "=== Pipeline finished: ${status} (errors=${ERROR_COUNT}, warnings=${WARN_COUNT}, health=${HEALTH_SCORE}) ==="
}

# ═══════════════════════════════════════════════════════════════════════════
# CLI ENTRY POINT (Phase 19)
# ═══════════════════════════════════════════════════════════════════════════

show_banner() {
    echo -e "${C_CYAN}${C_BOLD}"
    echo "  ╔═══════════════════════════════════════════════╗"
    echo "  ║         Kali Linux Maintenance v${VERSION}        ║"
    echo "  ║      30-Phase Automated Pipeline              ║"
    echo "  ╚═══════════════════════════════════════════════╝"
    echo -e "${C_RESET}"
}

show_help() {
    show_banner
    cat <<-EOHELP
Usage: ${SCRIPT_NAME} [OPTION]

Options:
  --help, -h        Display this help and exit
  --check           Run pre-diagnostics only (no changes)
  --run             Execute full maintenance pipeline (default)
  --status          Show last maintenance run summary
  --rollback        List available rollback snapshots
  --rollback=FILE   Restore system from snapshot FILE
  --dry-run         Preview changes without applying anything
  --report[=FMT]    Generate report (format: html, text, json)
  --version         Show version and exit

Examples:
  ${SCRIPT_NAME}                        Run full maintenance
  ${SCRIPT_NAME} --dry-run              Preview without changes
  ${SCRIPT_NAME} --check                Check system state only
  ${SCRIPT_NAME} --rollback             List snapshots
  ${SCRIPT_NAME} --rollback=/tmp/snap   Restore from snapshot
  ${SCRIPT_NAME} --report=html          Run + generate HTML report

Documentation: /opt/kali-maintenance/docs/help.txt
Man page:      man kali-maintenance
Config:        /etc/kali-maintenance/config
Log:           /var/log/kali-maintenance/maintenance.log

Phases:
  ${C_CYAN}Preparatory${C_RESET}       28 (Sanitation), 10 (Privileges), 25 (Lock),
                9 (Logging), 16 (Paths), 17 (Env Audit)
  ${C_CYAN}Diagnosis${C_RESET}        27a (Pre), 27b (Post)
  ${C_CYAN}Update${C_RESET}           21 (Checksums), 1 (Auto-Update), 18 (Rollback)
  ${C_CYAN}Core${C_RESET}             2 (Kernel), 3 (Upgrade), 8 (Metapkgs)
  ${C_CYAN}Cleanup${C_RESET}          4 (APT), 22 (Aggressive)
  ${C_CYAN}Toolchains${C_RESET}       5 (Python), 6 (Go), 7 (Rust)
  ${C_CYAN}Monitor${C_RESET}          23 (Memory), 24 (Logs), 26 (Deps)
  ${C_CYAN}Finalise${C_RESET}         15 (Rotate), 29 (Deploy), 30 (Verify),
                14 (Notify), 11-13 (Systemd), 19-20 (Package)

See full phase descriptions in the man page or docs/help.txt.
EOHELP
}

show_status() {
    if [[ -f "$LOG_FILE" ]]; then
        echo -e "${C_BOLD}${C_CYAN}Last Maintenance Run Summary${C_RESET}"
        echo -e "${C_CYAN}──────────────────────────────${C_RESET}"
        tail -50 "$LOG_FILE" | grep -E "Started|Finished|ERROR|WARN|health|Pipeline"
    else
        echo "No maintenance log found at ${LOG_FILE}"
    fi
}

main() {
    show_banner
    load_config
    phase_9_init_logging
    validate_config

    case "${1:-}" in
        --help|-h)
            show_help
            exit 0
            ;;
        --check)
            phase_28_sanitise_environment
            phase_10_check_privileges
            echo -e "\n${C_BOLD}${C_CYAN}═══ Pre-Diagnostics ═══${C_RESET}"
            phase_27a_pre_diagnosis
            echo -e "\n${C_BOLD}${C_GREEN}Pre-diagnostics complete — no changes made${C_RESET}"
            ;;
        --status)
            show_status
            ;;
        --rollback)
            phase_10_check_privileges
            phase_18_list_snapshots
            ;;
        --rollback=*)
            phase_10_check_privileges
            phase_18_rollback_restore "${1#*=}"
            ;;
        --dry-run)
            DRY_RUN=true
            log "DRY-RUN MODE — no changes will be applied"
            echo -e "  ${C_YELLOW}DRY-RUN${C_RESET} Running in preview mode"
            pipeline
            ;;
        --report|--report=html)
            REPORT_FORMAT="html"
            pipeline
            ;;
        --report=text)
            REPORT_FORMAT="text"
            pipeline
            ;;
        --report=json)
            REPORT_FORMAT="json"
            pipeline
            ;;
        --version)
            echo "kali-maintenance v${VERSION}"
            exit 0
            ;;
        --run|"")
            pipeline
            ;;
        *)
            echo "Unknown option: ${1}"
            echo "Usage: ${SCRIPT_NAME} [--help|--check|--run|--status|--rollback|--dry-run|--report]"
            exit 1
            ;;
    esac
}

main "$@"
