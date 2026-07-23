# Upgrade Guide

## Upgrading to 1.1.x from 1.0.x

*(placeholder for future versions)*

## Upgrading to 1.0.0 from 0.x (initial release)

### Breaking Changes
- None — this is the first stable release.

### Migration Steps
```bash
# If upgrading from a pre-release, remove old version first
sudo dpkg --purge kali-maintenance
rm -rf /opt/kali-maintenance
rm -rf /var/log/kali-maintenance

# Then install the new version
sudo dpkg -i kali-maintenance_1.0.0_all.deb
```

### Configuration Migration
The configuration file format changed in 1.0.0.
If you have a custom `/etc/kali-maintenance/config`, back it up before upgrade:
```bash
sudo cp /etc/kali-maintenance/config /etc/kali-maintenance/config.backup
sudo dpkg --configure kali-maintenance
```

### Verifying Upgrade
```bash
kali-maintenance --version
systemctl status kali-maintenance.timer
kali-maintenance --dry-run
```
