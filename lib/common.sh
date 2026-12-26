#!/usr/bin/env bash
# Shared helpers for VPS bootstrap. Sourced by setup.sh.

STATE_DIR="${STATE_DIR:-/var/lib/vps-bootstrap}"
LOG_FILE="${LOG_FILE:-/var/log/vps-bootstrap.log}"
SECRETS_FILE="${SECRETS_FILE:-/root/.vps-bootstrap/credentials}"
DRY_RUN="${DRY_RUN:-0}"

log() {
  local level="$1"
  shift
  local line
  line="$(date '+%Y-%m-%d %H:%M:%S') [$level] $*"
  printf '%s\n' "$line"
  if [[ "$DRY_RUN" != "1" ]]; then
    mkdir -p "$(dirname "$LOG_FILE")"
    printf '%s\n' "$line" >>"$LOG_FILE"
  fi
}

info() { log INFO "$@"; }
warn() { log WARN "$@"; }
error() { log ERROR "$@"; }

die() {
  error "$@"
  exit 1
}

have_cmd() {
  command -v "$1" >/dev/null 2>&1
}

have_systemd() {
  [[ -d /run/systemd/system ]] && have_cmd systemctl
}

run() {
  if [[ "$DRY_RUN" == "1" ]]; then
    info "dry-run: $*"
    return 0
  fi
  "$@"
}

ensure_dir() {
  local dir="$1"
  local mode="${2:-0755}"
  if [[ "$DRY_RUN" == "1" ]]; then
    info "dry-run: mkdir -p $dir"
    return 0
  fi
  mkdir -p "$dir"
  chmod "$mode" "$dir"
}

write_file() {
  local path="$1"
  local mode="${2:-0644}"
  if [[ "$DRY_RUN" == "1" ]]; then
    info "dry-run: write $path"
    cat >/dev/null
    return 0
  fi
  mkdir -p "$(dirname "$path")"
  cat >"$path"
  chmod "$mode" "$path"
}

append_once() {
  local path="$1"
  local line="$2"
  if [[ "$DRY_RUN" == "1" ]]; then
    info "dry-run: append to $path: $line"
    return 0
  fi
  mkdir -p "$(dirname "$path")"
  touch "$path"
  grep -Fqx "$line" "$path" || printf '%s\n' "$line" >>"$path"
}

mark_done() {
  local name="$1"
  if [[ "$DRY_RUN" == "1" ]]; then
    return 0
  fi
  ensure_dir "$STATE_DIR"
  date -Iseconds >"$STATE_DIR/$name.done"
}

is_done() {
  [[ -f "$STATE_DIR/$1.done" ]]
}

random_secret() {
  if have_cmd openssl; then
    openssl rand -base64 24 | tr -d '/+=' | head -c 24
  else
    tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24
  fi
}

save_secret() {
  local key="$1"
  local value="$2"
  if [[ "$DRY_RUN" == "1" ]]; then
    info "dry-run: save secret $key"
    return 0
  fi
  ensure_dir "$(dirname "$SECRETS_FILE")" 0700
  touch "$SECRETS_FILE"
  chmod 0600 "$SECRETS_FILE"
  if grep -q "^${key}=" "$SECRETS_FILE" 2>/dev/null; then
    sed -i "s|^${key}=.*|${key}=${value}|" "$SECRETS_FILE"
  else
    printf '%s=%s\n' "$key" "$value" >>"$SECRETS_FILE"
  fi
}

load_secret() {
  local key="$1"
  if [[ -f "$SECRETS_FILE" ]]; then
    awk -F= -v k="$key" '$1 == k { print substr($0, index($0, "=") + 1); exit }' "$SECRETS_FILE"
  fi
}

ensure_secret() {
  local key="$1"
  local current
  current="$(load_secret "$key")"
  if [[ -n "$current" ]]; then
    printf '%s' "$current"
    return 0
  fi
  local value
  value="$(random_secret)"
  save_secret "$key" "$value"
  printf '%s' "$value"
}

target_users() {
  local users=("root")
  if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
    users+=("$SUDO_USER")
  fi
  if [[ -n "${BOOTSTRAP_USER:-}" && "${BOOTSTRAP_USER}" != "root" ]]; then
    local seen=0
    local u
    for u in "${users[@]}"; do
      [[ "$u" == "$BOOTSTRAP_USER" ]] && seen=1
    done
    [[ "$seen" == "0" ]] && users+=("$BOOTSTRAP_USER")
  fi
  printf '%s\n' "${users[@]}"
}

user_home() {
  local user="$1"
  getent passwd "$user" | cut -d: -f6 || true
}

apt_is_locked() {
  if have_cmd fuser; then
    fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1 \
      || fuser /var/lib/dpkg/lock >/dev/null 2>&1 \
      || fuser /var/lib/apt/lists/lock >/dev/null 2>&1
    return $?
  fi
  pgrep -x apt-get >/dev/null 2>&1 \
    || pgrep -x apt >/dev/null 2>&1 \
    || pgrep -x dpkg >/dev/null 2>&1 \
    || pgrep -f unattended-upgrade >/dev/null 2>&1
}

wait_for_apt() {
  local i=0
  while apt_is_locked; do
    i=$((i + 1))
    if ((i > 90)); then
      die "Пакетный менеджер занят слишком долго. Дождитесь окончания cloud-init/apt и запустите снова."
    fi
    info "Жду освобождения apt (${i})..."
    sleep 2
  done
}

apt_update() {
  wait_for_apt
  run env DEBIAN_FRONTEND=noninteractive apt-get update -y
}

apt_install() {
  wait_for_apt
  run env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a \
    apt-get install -y --no-install-recommends "$@"
}

service_enable_now() {
  local unit="$1"
  if ! have_systemd; then
    warn "systemd недоступен, пропускаю запуск $unit"
    return 0
  fi
  run systemctl daemon-reload
  run systemctl enable --now "$unit"
}

service_restart() {
  local unit="$1"
  if ! have_systemd; then
    warn "systemd недоступен, пропускаю перезапуск $unit"
    return 0
  fi
  run systemctl restart "$unit"
}

require_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    die "Запустите скрипт от root: sudo bash setup.sh"
  fi
}
