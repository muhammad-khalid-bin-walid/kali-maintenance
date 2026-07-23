# Support

## Community

- **Documentation**: `kali-maintenance --help` or `man kali-maintenance`
- **Discussions**: GitHub Discussions tab
- **Issues**: GitHub Issues (bug reports, feature requests)

## Troubleshooting

### Check the Log
```bash
cat /var/log/kali-maintenance/maintenance.log
cat /var/log/kali-maintenance/errors.log
```

### Run in Dry-Run Mode
```bash
sudo kali-maintenance --dry-run
```

### Check Timer Status
```bash
systemctl status kali-maintenance.timer
systemctl list-timers kali-maintenance.timer
```

### Run Manually
```bash
sudo kali-maintenance --run
```

### Rollback
```bash
sudo kali-maintenance --rollback          # list snapshots
sudo kali-maintenance --rollback=/path    # restore snapshot
```

## Reporting Issues

See [CONTRIBUTING.md](CONTRIBUTING.md) for bug report guidelines.

## Commercial Support

For commercial support arrangements, contact the maintainers.
