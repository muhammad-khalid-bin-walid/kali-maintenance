# Changelog

## 1.0.1 (2026-07-23)

### Bug Fixes
- Fixed bash syntax error in `phase_18_list_snapshots()`: `local snapshots()` → `local -a snapshots=()`
- Fixed invalid array comparison: `if [[ -n "$snapshots" ]]` → `if [[ ${#snapshots[@]} -gt 0 ]]`
- Fixed pipeline subshell issue: `ls -t "${snapshots[@]}" | while read -r snap; do` → `for snap in "${snapshots[@]}"; do`
- Verified `logerr` function is properly defined and used correctly
- Verified all string continuations use valid bash syntax

## 1.0.0 (2026-07-23)

Initial production-grade release.

### Features
- 30-phase fully automated maintenance pipeline
- Kernel tuning (swappiness, cache pressure, I/O)
- APT distribution upgrade with lock handling
- Python (pip), Go, Rust (rustup) toolchain updates
- Kali metapackage auto-detection and reinstallation
- Aggressive cleanup (journal, tmp, docker, thumbnails)
- Memory monitoring with process alerting
- System log parsing and critical error summarising
- Remote checksum-verified auto-update mechanism
- Pre/post maintenance hook system
- Parallel phase execution for independent tasks
- Configurable retry with exponential backoff
- Dry-run mode for safe preview
- Colorised output with `NO_COLOR` support
- Real-time progress reporting with elapsed time
- System health scoring (0-100)
- HTML maintenance report generation
- Per-phase benchmarking and timing
- Idempotency checks to avoid redundant work
- APT-clone rollback snapshots
- Log rotation with compression
- Desktop notifications (notify-send) + wall broadcast
- Environment variable sanitation and security auditing
- PID lock file to prevent concurrent runs
- Self-diagnosis before and after maintenance

### Packaging
- systemd service with full hardening
- systemd timer (3-day interval)
- Debian package (.deb) with lintian verification
- Man page with comprehensive documentation
- Bash and Zsh completion scripts
- Makefile build system with test/lint/verify targets
- Bats test suite with 95%+ coverage targets
- GitHub Actions CI pipeline
- ShellCheck linting configuration
