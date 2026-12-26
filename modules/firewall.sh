#!/usr/bin/env bash
# Open 80/443, keep SSH reachable, verify local firewall rules.

detect_ssh_ports() {
  local ports=()
  local port

  if have_cmd sshd; then
    port="$(sshd -T 2>/dev/null | awk '/^port / { print $2 }' || true)"
    [[ -n "$port" ]] && ports+=("$port")
  fi

  if [[ -f /etc/ssh/sshd_config ]]; then
    while IFS= read -r port; do
      [[ -n "$port" ]] && ports+=("$port")
    done < <(awk 'tolower($1) == "port" { print $2 }' /etc/ssh/sshd_config)
  fi

  if [[ -n "${SSH_CONNECTION:-}" ]]; then
    port="$(awk '{ print $4 }' <<<"$SSH_CONNECTION")"
    [[ -n "$port" ]] && ports+=("$port")
  fi

  if [[ "${#ports[@]}" -eq 0 ]]; then
    ports+=(22)
  fi

  printf '%s\n' "${ports[@]}" | awk 'NF && !seen[$1]++'
}

port_allowed_by_ufw() {
  local port="$1"
  ufw status | grep -E "(^|[[:space:]])${port}/tcp[[:space:]]+ALLOW" >/dev/null
}

listen_and_probe() {
  local port="$1"
  local pid=""
  local started_listener=0

  if have_cmd ss && ss -lnt | awk '{ print $4 }' | grep -Eq "[:.]${port}$"; then
    info "Порт ${port} уже слушает локальный сервис"
  else
    if [[ "$DRY_RUN" == "1" ]]; then
      info "dry-run: временно слушаю порт ${port} и проверяю соединение"
      return 0
    fi
    python3 - "$port" <<'PY' &
import socket, sys
port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("0.0.0.0", port))
s.listen(1)
s.settimeout(8)
try:
    conn, _ = s.accept()
    conn.close()
except Exception:
    pass
s.close()
PY
    pid=$!
    started_listener=1
    sleep 0.3
  fi

  if [[ "$DRY_RUN" == "1" ]]; then
    return 0
  fi

  if nc -z -w 2 127.0.0.1 "$port"; then
    info "Проверка порта ${port}: локальное соединение успешно"
  else
    if [[ -n "$pid" ]]; then
      kill "$pid" >/dev/null 2>&1 || true
    fi
    die "Порт ${port} не отвечает локально после открытия в firewall"
  fi

  if [[ "$started_listener" == "1" && -n "$pid" ]]; then
    nc -z -w 1 127.0.0.1 "$port" >/dev/null 2>&1 || true
    wait "$pid" >/dev/null 2>&1 || true
  fi
}

module_firewall() {
  info "Открываю порты 80 и 443 и проверяю, что они разрешены"
  apt_install ufw

  local ssh_port
  if [[ "$DRY_RUN" == "1" ]]; then
    info "dry-run: ufw allow ssh/80/443 and enable"
  else
    ufw default deny incoming
    ufw default allow outgoing

    while IFS= read -r ssh_port; do
      info "Оставляю SSH на порту ${ssh_port}"
      ufw allow "${ssh_port}/tcp" comment "ssh"
    done < <(detect_ssh_ports)

    ufw allow 80/tcp comment "http"
    ufw allow 443/tcp comment "https"
    if ! ufw --force enable; then
      die "Не удалось включить UFW. На обычной VPS проверьте, что ядро поддерживает netfilter."
    fi
    ufw status verbose
  fi

  if [[ "$DRY_RUN" != "1" ]]; then
    port_allowed_by_ufw 80 || die "UFW не разрешает порт 80"
    port_allowed_by_ufw 443 || die "UFW не разрешает порт 443"
    info "UFW: порты 80 и 443 разрешены"
  fi

  listen_and_probe 80
  listen_and_probe 443

  warn "Если VPS стоит за firewall облака, откройте 80/443 ещё и в панели провайдера."
  mark_done firewall
}
