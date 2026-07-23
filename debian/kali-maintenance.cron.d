# Logrotate for kali-maintenance — runs daily at 6:25am
25 6 * * * root /usr/sbin/logrotate /etc/logrotate.d/kali-maintenance >/dev/null 2>&1
