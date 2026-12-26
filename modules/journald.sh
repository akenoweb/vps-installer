#!/usr/bin/env bash
# Keep journald logs for one week and vacuum them on a weekly timer.

module_journald() {
  info "Настраиваю journald: хранение и ротация логов раз в неделю"

  write_file /etc/systemd/journald.conf.d/99-weekly-rotation.conf 0644 <<'EOF'
[Journal]
Storage=persistent
Compress=yes
MaxRetentionSec=1week
MaxFileSec=1day
SystemMaxUse=1G
RuntimeMaxUse=200M
ForwardToSyslog=no
EOF

  write_file /etc/systemd/system/journald-weekly-vacuum.service 0644 <<'EOF'
[Unit]
Description=Vacuum systemd journal logs older than one week
After=systemd-journald.service

[Service]
Type=oneshot
ExecStart=/usr/bin/journalctl --rotate
ExecStart=/usr/bin/journalctl --vacuum-time=7d
ExecStart=/usr/bin/journalctl --vacuum-size=1G
EOF

  write_file /etc/systemd/system/journald-weekly-vacuum.timer 0644 <<'EOF'
[Unit]
Description=Weekly journald log rotation and vacuum

[Timer]
OnCalendar=weekly
Persistent=true
RandomizedDelaySec=30m

[Install]
WantedBy=timers.target
EOF

  if have_systemd; then
    run mkdir -p /var/log/journal
    service_restart systemd-journald
    run systemctl daemon-reload
    run systemctl enable --now journald-weekly-vacuum.timer
    if [[ "$DRY_RUN" != "1" ]]; then
      journalctl --vacuum-time=7d >/dev/null || true
      systemctl list-timers journald-weekly-vacuum.timer --no-pager || true
    fi
  else
    warn "systemd недоступен: конфиг journald записан, таймер не активирован"
  fi

  mark_done journald
}
