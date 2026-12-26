#!/usr/bin/env bash
# Silo: MinIO-compatible S3 object storage on localhost.

SILO_DATA_DIR="${SILO_DATA_DIR:-/var/lib/silo}"
SILO_API_PORT="9000"
SILO_CONSOLE_PORT="9001"
SILO_API_ADDR="127.0.0.1:9000"
SILO_CONSOLE_ADDR="127.0.0.1:9001"

saved_silo_port() {
  local kind="$1"
  local value=""
  if [[ -f /etc/default/silo ]]; then
    if [[ "$kind" == "api" ]]; then
      value="$(sed -n 's/.*--address 127\.0\.0\.1:\([0-9][0-9]*\).*/\1/p' /etc/default/silo | head -n1)"
    else
      value="$(sed -n 's/.*--console-address 127\.0\.0\.1:\([0-9][0-9]*\).*/\1/p' /etc/default/silo | head -n1)"
    fi
  fi
  printf '%s' "$value"
}

choose_silo_ports() {
  pick_host_port 9000 silo "$(saved_silo_port api)"
  SILO_API_PORT="$PICK_HOST_PORT_RESULT"
  pick_host_port 9001 silo "$(saved_silo_port console)"
  SILO_CONSOLE_PORT="$PICK_HOST_PORT_RESULT"
  SILO_API_ADDR="127.0.0.1:${SILO_API_PORT}"
  SILO_CONSOLE_ADDR="127.0.0.1:${SILO_CONSOLE_PORT}"
}

github_latest_deb() {
  local repo="$1"
  local prefix="$2"
  local arch="$3"
  python3 - "$repo" "$prefix" "$arch" <<'PY'
import json, sys, urllib.request

repo, prefix, arch = sys.argv[1], sys.argv[2], sys.argv[3]
req = urllib.request.Request(
    f"https://api.github.com/repos/{repo}/releases/latest",
    headers={
        "Accept": "application/vnd.github+json",
        "User-Agent": "vps-bootstrap",
    },
)
with urllib.request.urlopen(req, timeout=30) as response:
    release = json.load(response)

suffix = f"_{arch}.deb"
for asset in release.get("assets", []):
    name = asset.get("name", "")
    if name.startswith(prefix) and name.endswith(suffix):
        print(asset["browser_download_url"])
        raise SystemExit(0)
raise SystemExit(f"Не найден {prefix}*{suffix} в последнем релизе {repo}")
PY
}

download_verified_deb() {
  local url="$1"
  local dest="$2"
  local expected actual

  info "Скачиваю ${url##*/}"
  curl -fsSL "$url" -o "$dest"
  expected="$(curl -fsSL "${url}.sha256sum" | awk '{ print $1; exit }')"
  actual="$(sha256sum "$dest" | awk '{ print $1 }')"
  if [[ -z "$expected" || "$expected" != "$actual" ]]; then
    die "Контрольная сумма пакета ${dest##*/} не совпала"
  fi
}

install_github_deb() {
  local repo="$1"
  local prefix="$2"
  local url tmp

  url="$(github_latest_deb "$repo" "$prefix" "$OS_ARCH")"
  tmp="$(mktemp -d)"
  download_verified_deb "$url" "${tmp}/${prefix}.deb"
  if ! DEBIAN_FRONTEND=noninteractive dpkg --force-confdef --force-confold -i "${tmp}/${prefix}.deb"; then
    apt_install -f
  fi
  rm -rf "$tmp"
}

wait_for_silo() {
  local i
  for i in $(seq 1 30); do
    if curl -fsS "http://${SILO_API_ADDR}/minio/health/live" >/dev/null 2>&1; then
      info "Silo API отвечает на ${SILO_API_ADDR}"
      return 0
    fi
    sleep 1
  done
  die "Silo не ответил на http://${SILO_API_ADDR}/minio/health/live"
}

silo_root_user() {
  local user
  user="$(load_secret SILO_ROOT_USER)"
  if [[ -z "$user" ]]; then
    user="siloadmin"
    save_secret SILO_ROOT_USER "$user"
  fi
  printf '%s' "$user"
}

configure_silo() {
  local user pass
  user="$(silo_root_user)"
  pass="$(ensure_secret SILO_ROOT_PASSWORD)"

  if [[ "$DRY_RUN" == "1" ]]; then
    info "dry-run: configure Silo on free localhost ports, data ${SILO_DATA_DIR}"
    return 0
  fi

  choose_silo_ports

  if ! id -u silo >/dev/null 2>&1; then
    die "После установки пакета silo не найден системный пользователь silo"
  fi

  mkdir -p "$SILO_DATA_DIR"
  chown silo:silo "$SILO_DATA_DIR"
  chmod 0750 "$SILO_DATA_DIR"

  write_file /etc/default/silo 0640 <<EOF
# Managed by vps-bootstrap. Silo keeps the MINIO_* names for S3 compatibility.
MINIO_VOLUMES="${SILO_DATA_DIR}"
MINIO_OPTS="--address ${SILO_API_ADDR} --console-address ${SILO_CONSOLE_ADDR}"
MINIO_ROOT_USER="${user}"
MINIO_ROOT_PASSWORD="${pass}"
EOF
  chown root:silo /etc/default/silo
  chmod 0640 /etc/default/silo

  service_enable_now silo
  service_restart silo
}

module_silo() {
  info "Ставлю Silo: S3-хранилище, совместимое с MinIO"
  apt_update
  apt_install ca-certificates curl python3

  case "$OS_ARCH" in
    amd64 | arm64) ;;
    *) die "Пакеты Silo есть только для amd64 и arm64, сейчас: ${OS_ARCH}" ;;
  esac

  if [[ "$DRY_RUN" == "1" ]]; then
    info "dry-run: download and install latest Silo and mcli debs for ${OS_ARCH}"
    info "dry-run: pick free localhost ports for S3 API and console"
    configure_silo
    mark_done silo
    return 0
  fi

  install_github_deb pgsty/silo silo_
  install_github_deb pgsty/mc mcli_
  configure_silo

  if have_systemd; then
    wait_for_silo
  fi

  if have_cmd mcli; then
    mcli --version || true
  fi
  if have_cmd silo; then
    silo --version || true
  fi

  info "S3 API:     http://${SILO_API_ADDR}"
  info "Консоль:    http://${SILO_CONSOLE_ADDR}"
  info "Логин:      $(silo_root_user) / пароль в ${SECRETS_FILE}"
  info "Клиент:     mcli alias set local http://${SILO_API_ADDR} USER PASSWORD"
  info "Снаружи сервис не публикуется. Для консоли: ssh -L ${SILO_CONSOLE_PORT}:127.0.0.1:${SILO_CONSOLE_PORT} root@server"

  mark_done silo
}
