# Kali Linux Maintenance Pipeline

[![CI](https://github.com/yourorg/kali-maintenance/actions/workflows/ci.yml/badge.svg)](https://github.com/yourorg/kali-maintenance/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![ShellCheck](https://img.shields.io/badge/ShellCheck-passing-brightgreen)](https://github.com/koalaman/shellcheck)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](CONTRIBUTING.md)

**30-phase automated maintenance pipeline for Kali Linux.** Runs via systemd timer every 3 days. Handles kernel tuning, distribution upgrades, toolchain updates, cache cleanup, memory monitoring, log analysis, and rollback snapshots — all with desktop notifications and HTML report generation.

## Features

- **30 comprehensive phases** — from environment sanitation to package verification
- **Kernel tuning** — swappiness, cache pressure, dirty ratios, NUMA balancing
- **Dist-upgrade** — full `apt full-upgrade` with dpkg lock handling and retry logic
- **Toolchain updates** — Python (pip), Go, Rust (rustup)
- **Kali metapackages** — auto-detects variant (XFCE, GNOME, headless, large, nethunter)
- **Aggressive cleanup** — journald vacuum, /tmp, Docker, thumbnail caches
- **Memory monitoring** — alerts if available RAM drops below configured threshold
- **Log analysis** — parses journald for critical errors, summarises top offenders
- **Rollback snapshots** — apt-clone before every run, keeps last 5
- **Remote auto-update** — SHA256 checksum-verified script updates
- **Desktop notifications** — notify-send + wall broadcast
- **HTML/text/JSON reports** — per-phase timing, health score, phase table
- **Dry-run mode** — preview without changes
- **Hook system** — pre/post maintenance hook scripts
- **Health scoring** — 0-100 index updated after each phase
- **Systemd hardened service** — ProtectSystem, NoNewPrivileges, PrivateTmp, and more

## Quick Start

```bash
# Install the .deb
sudo dpkg -i kali-maintenance_1.0.0_all.deb

# Or install directly
sudo make install

# Run full maintenance
sudo kali-maintenance

# Preview without changes
sudo kali-maintenance --dry-run

# Run pre-diagnostics only
sudo kali-maintenance --check

# Run and generate HTML report
sudo kali-maintenance --report=html

# View reports
ls /var/log/kali-maintenance/reports/
```

## Documentation

| Resource | Path |
|----------|------|
| Help | `kali-maintenance --help` or `man kali-maintenance` |
| Full manual | `/opt/kali-maintenance/docs/help.txt` |
| Configuration | `/etc/kali-maintenance/config` |
| Logs | `/var/log/kali-maintenance/` |
| Reports | `/var/log/kali-maintenance/reports/` |
| Rollback snapshots | `/var/log/kali-maintenance/rollback/` |
| Hooks (pre) | `/opt/kali-maintenance/hooks/pre-maintenance.d/` |
| Hooks (post) | `/opt/kali-maintenance/hooks/post-maintenance.d/` |

## All 30 Phases

| # | Phase | Function |
|---|-------|----------|
| 1 | Auto-Update Script | Remote checksum verification + self-replace |
| 2 | Kernel Performance Tuning | sysctl: swappiness, cache pressure, dirty ratios |
| 3 | System Distribution Upgrade | apt update + full-upgrade + fix-broken |
| 4 | APT Cleanup & Orphans | autoremove, autoclean, purge archives |
| 5 | Python Package Updates | pip list --outdated → upgrade |
| 6 | Go Tools Update | go install pkg@latest for all GOPATH tools |
| 7 | Rust Toolchain Update | rustup update stable + self update |
| 8 | Kali Metapackages | Auto-detect variant → --reinstall |
| 9 | Structured Logging | Timestamped, level-based, dual output |
| 10 | Privilege Verification | Root check, exit 2 if not root |
| 11 | systemd Service | Hardened oneshot unit (Phase 11) |
| 12 | systemd Timer | 3-day interval with 1h randomised delay |
| 13 | Timer Auto-Enable | postinst enables, prerm disables |
| 14 | Desktop Notifications | notify-send + wall broadcast |
| 15 | Log Rotation | logrotate or manual rotate+compress |
| 16 | Directory Compatibility | XDG, HOME, /var/log fallback paths |
| 17 | Environment Audit | Whitelist-based env var scanning |
| 18 | Rollback Snapshot | apt-clone pre-run, keep last 5 |
| 19 | CLI & Documentation | argparse, man page, bash/zsh completions |
| 20 | Debian Packaging | dpkg-buildpackage with lintian verification |
| 21 | Remote Checksum | SHA256SUMS fetch, GPG validation |
| 22 | Aggressive Cleanup | journal, /tmp, Docker, thumbnails |
| 23 | Memory Monitoring | /proc/meminfo, top consumer alert |
| 24 | Log Parsing | journalctl -p err summary |
| 25 | Process Lifecycle | PID lock file, prevent concurrent runs |
| 26 | Dependency Validation | GPG key check for 3rd-party repos |
| 27a | Pre-Maintenance Diagnosis | Disk, network, memory, load |
| 27b | Post-Maintenance Diagnosis | Packages, services, APT audit |
| 28 | Environment Sanitation | Strip LD_PRELOAD, reset IFS, Shellshock check |
| 29 | Deployment Config | Auto-generate deploy.conf per host |
| 30 | Package Verification | File integrity + timer status |

## Building from Source

```bash
git clone https://github.com/yourorg/kali-maintenance.git
cd kali-maintenance
make lint          # ShellCheck
make test          # Bats tests
make build         # dpkg-buildpackage → .deb
make verify        # lintian check
```

## License

MIT — see [LICENSE](LICENSE).

## Security

Found a vulnerability? See [SECURITY.md](SECURITY.md) for our disclosure policy.

Thanks for using this tool! If you find it useful, please consider starring the repository and contributing back with improvements or bug fixes.
