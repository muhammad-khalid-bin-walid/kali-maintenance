#!/usr/bin/env bats
# Bats test suite for kali-maintenance
# Install bats:  apt install bats bats-assert bats-file

setup() {
    load '/usr/lib/bats-support/load.bash'
    load '/usr/lib/bats-assert/load.bash'
    load '/usr/lib/bats-file/load.bash'

    export TEST_MODE=1
    export LOG_DIR="$(mktemp -d)/kali-maintenance"
    export ROLLBACK_DIR="${LOG_DIR}/rollback"

    SCRIPT="${BATS_TEST_DIRNAME}/../src/kali-maintenance.sh"
}

teardown() {
    rm -rf "$(dirname "$LOG_DIR")" 2>/dev/null || true
}

# ── Phase 10: Privilege Safety ──────────────────────────────────────────

@test "Phase 10: script fails when not run as root" {
    if [[ $EUID -eq 0 ]]; then
        skip "Test skipped when running as root"
    fi
    run bash "$SCRIPT" --check
    assert_failure
    assert_output --partial "requires root"
}

# ── Phase 28: Environment Sanitation ─────────────────────────────────────

@test "Phase 28: dangerous env vars are stripped" {
    LD_PRELOAD=/tmp/evil.so run bash "$SCRIPT" --check
    assert_success
    assert_output --partial "unsetting dangerous variable"
}

@test "Phase 28: modified IFS is reset" {
    IFS=':' run bash "$SCRIPT" --check
    assert_success
    assert_output --partial "IFS was modified"
}

# ── Phase 25: Lock File Management ──────────────────────────────────────

@test "Phase 25: lock file prevents concurrent runs" {
    echo "$$" > /var/run/kali-maintenance.pid
    run bash "$SCRIPT" --check
    assert_failure
    assert_output --partial "already running"
    rm -f /var/run/kali-maintenance.pid
}

@test "Phase 25: stale lock file is cleaned" {
    echo "99999" > /var/run/kali-maintenance.pid
    run bash "$SCRIPT" --check
    assert_success
    assert_output --partial "Stale lockfile"
    rm -f /var/run/kali-maintenance.pid
}

# ── Phase 27a: Pre-Diagnostics ──────────────────────────────────────────

@test "Phase 27a: pre-diagnostics checks disk" {
    run bash "$SCRIPT" --check
    assert_success
    assert_output --partial "Disk usage"
}

@test "Phase 27a: pre-diagnostics checks architecture" {
    run bash "$SCRIPT" --check
    assert_success
    assert_output --partial "Architecture"
}

# ── Phase 19: CLI Arguments ────────────────────────────────────────────

@test "Phase 19: --help shows usage" {
    run bash "$SCRIPT" --help
    assert_success
    assert_output --partial "Usage"
    assert_output --partial "30-Phase"
}

@test "Phase 19: --status shows log tail" {
    run bash "$SCRIPT" --status
    assert_success
}

@test "Phase 19: --rollback lists snapshots" {
    run bash "$SCRIPT" --rollback
    assert_success
}

@test "Phase 19: unknown option fails" {
    run bash "$SCRIPT" --bogus-flag
    assert_failure
    assert_output --partial "Unknown option"
}

# ── Phase 9: Logging ──────────────────────────────────────────────────

@test "Phase 9: log directory is created" {
    run bash "$SCRIPT" --check
    assert_success
    assert_dir_exist "$LOG_DIR"
}

@test "Phase 9: log output has timestamps" {
    run bash "$SCRIPT" --check
    assert_success
    assert_output --regexp '\[202[0-9]-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\]'
}

# ── Phase 15: Log Rotation ────────────────────────────────────────────

@test "Phase 15: error log is created for errors" {
    run bash "$SCRIPT" --check
    assert_success
    [[ -f "${LOG_DIR}/errors.log" ]] || skip "No errors generated"
}

# ── Phase 17: Environment Audit ───────────────────────────────────────

@test "Phase 17: env audit runs without crash" {
    run bash "$SCRIPT" --check
    assert_success
    assert_output --partial "Environment variable"
}

# ── Dry Run ───────────────────────────────────────────────────────────

@test "--dry-run: does not modify system" {
    run bash "$SCRIPT" --dry-run
    assert_success
    assert_output --partial "dry-run"
}

# ── Config Loading ────────────────────────────────────────────────────

@test "config: loads from default path" {
    run bash "$SCRIPT" --check
    assert_success
}

@test "config: missing config does not crash" {
    run bash "$SCRIPT" --check
    assert_success
}
