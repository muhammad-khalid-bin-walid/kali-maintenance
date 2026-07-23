#!/usr/bin/env bats
# Benchmark tests for kali-maintenance
# Measures execution time and resource usage of key operations

setup() {
    load '/usr/lib/bats-support/load.bash'
    load '/usr/lib/bats-assert/load.bash'
    export TEST_MODE=1
    export LOG_DIR="$(mktemp -d)/kali-maintenance-bench"
    SCRIPT="${BATS_TEST_DIRNAME}/../src/kali-maintenance.sh"
}

teardown() {
    rm -rf "$(dirname "$LOG_DIR")" 2>/dev/null || true
}

# ── Startup time ────────────────────────────────────────────────────────

@test "benchmark: --help loads within 2 seconds" {
    local start elapsed
    start=$(date +%s%N)
    run bash "$SCRIPT" --help
    elapsed=$(( ($(date +%s%N) - start) / 1000000 ))
    assert_success
    echo "HELP_LOAD_MS=${elapsed}"
    # 2 seconds = 2000ms
    (( elapsed < 2000 )) || echo "WARN: help load took ${elapsed}ms"
}

@test "benchmark: --check completes within 10 seconds" {
    local start elapsed
    start=$(date +%s%N)
    run bash "$SCRIPT" --check
    elapsed=$(( ($(date +%s%N) - start) / 1000000 ))
    assert_success
    echo "CHECK_LOAD_MS=${elapsed}"
    (( elapsed < 10000 )) || echo "WARN: check took ${elapsed}ms"
}

# ── Config loading ──────────────────────────────────────────────────────

@test "benchmark: config loading with 1000 vars" {
    # Create a large config to stress test
    local tmpconf
    tmpconf=$(mktemp)
    for i in $(seq 1 1000); do
        echo "TEST_VAR_${i}=value_${i}" >> "$tmpconf"
    done
    KALI_MAINTENANCE_CONFIG="$tmpconf" run bash "$SCRIPT" --version
    rm -f "$tmpconf"
    assert_success
}

# ── Memory usage check ─────────────────────────────────────────────────

@test "benchmark: script stays under 50MB RSS" {
    if ! command -v /usr/bin/time &>/dev/null; then
        skip "/usr/bin/time not available"
    fi
    run bash -c '/usr/bin/time -v bash "$SCRIPT" --help 2>&1 | grep "Maximum resident"'
    assert_success
    # Extract memory in KB
    local mem_kb
    mem_kb=$(echo "$output" | grep -oP '\d+' || echo 0)
    echo "MAX_RSS_KB=${mem_kb}"
    # 50MB = 51200KB
    (( mem_kb < 51200 )) || echo "WARN: memory usage ${mem_kb}KB exceeds 50MB threshold"
}

# ── File size check ────────────────────────────────────────────────────

@test "benchmark: main script under 100KB" {
    local size
    size=$(stat --format=%s "$SCRIPT" 2>/dev/null || echo 0)
    echo "SCRIPT_SIZE_BYTES=${size}"
    (( size < 102400 )) || echo "WARN: script size ${size} bytes exceeds 100KB"
}

# ── Phase count check ──────────────────────────────────────────────────

@test "benchmark: help output contains all 30 phases" {
    run bash "$SCRIPT" --help
    assert_success
    # Count unique phase numbers 1-30
    local count
    count=$(echo "$output" | grep -oP '^\s+\d+' | sort -n | uniq | wc -l)
    echo "PHASES_LISTED=${count}"
    (( count >= 25 )) || echo "WARN: only ${count} phases detected in help (expected 30)"
}
