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

APT_LOCK_HOLDER=""

apt_lock_paths() {
  printf '%s\n' \
    /var/lib/dpkg/lock-frontend \
    /var/lib/dpkg/lock \
    /var/lib/apt/lists/lock \
    /var/cache/apt/archives/lock
}

apt_lock_line_for_inode() {
  local inode="$1"
  [[ -r /proc/locks ]] || return 1
  awk -v suffix=":${inode}" '
    {
      for (i = 1; i <= NF; i++) {
        if ($i ~ (suffix "$")) {
          print
          exit
        }
      }
    }
  ' /proc/locks
}

apt_lock_pid_from_line() {
  local line="$1"
  awk '{
    for (i = 1; i <= NF; i++) {
      if ($i == "WRITE" || $i == "READ") {
        print $(i + 1)
        exit
      }
    }
  }' <<<"$line"
}

apt_describe_pid() {
  local pid="$1"
  local args=""
  if [[ -n "$pid" && "$pid" != "-1" ]]; then
    args="$(ps -p "$pid" -o args= 2>/dev/null | head -n1 || true)"
  fi
  if [[ -n "$args" ]]; then
    printf '%s %s' "$pid" "$args"
  elif [[ -n "$pid" ]]; then
    printf 'pid %s' "$pid"
  fi
}

apt_is_locked() {
  local lock inode line pid holder=""
  APT_LOCK_HOLDER=""

  while IFS= read -r lock; do
    [[ -e "$lock" ]] || continue
    inode="$(stat -c '%i' "$lock" 2>/dev/null || true)"
    [[ -n "$inode" ]] || continue
    line="$(apt_lock_line_for_inode "$inode" || true)"
    if [[ -n "$line" ]]; then
      pid="$(apt_lock_pid_from_line "$line")"
      holder="$(apt_describe_pid "$pid")"
      APT_LOCK_HOLDER="${holder:-$lock}"
      return 0
    fi
  done < <(apt_lock_paths)

  if [[ -r /proc/locks ]]; then
    return 1
  fi

  if have_cmd fuser; then
    for lock in /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock /var/lib/apt/lists/lock; do
      pid="$(fuser "$lock" 2>/dev/null | awk '{ print $1; exit }')"
      if [[ -n "$pid" ]]; then
        APT_LOCK_HOLDER="$(apt_describe_pid "$pid")"
        return 0
      fi
    done
    return 1
  fi

  # Last resort on a system without /proc/locks and fuser.
  # Do not match unattended-upgrade by name: Ubuntu keeps
  # unattended-upgrade-shutdown running even when apt is idle.
  if pgrep -x apt-get >/dev/null 2>&1 \
    || pgrep -x apt >/dev/null 2>&1 \
    || pgrep -x dpkg >/dev/null 2>&1; then
    APT_LOCK_HOLDER="apt/dpkg"
    return 0
  fi
  return 1
}

wait_for_apt() {
  local i=0
  local max=300
  while apt_is_locked; do
    i=$((i + 1))
    if ((i > max)); then
      die "Пакетный менеджер занят слишком долго${APT_LOCK_HOLDER:+: $APT_LOCK_HOLDER}. Дождитесь окончания cloud-init/apt и запустите снова."
    fi
    if [[ -n "$APT_LOCK_HOLDER" ]]; then
      info "Жду освобождения apt (${i}): ${APT_LOCK_HOLDER}"
    else
      info "Жду освобождения apt (${i})..."
    fi
    sleep 2
  done
}

apt_update() {
  wait_for_apt
  run env DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=180 update -y
}

apt_install() {
  wait_for_apt
  run env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a \
    apt-get -o DPkg::Lock::Timeout=180 install -y --no-install-recommends "$@"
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

PICKED_HOST_PORTS=""

port_can_bind() {
  local port="$1"
  python3 - "$port" <<'PY'
import socket, sys
port = int(sys.argv[1])
sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
try:
    sock.bind(("127.0.0.1", port))
except OSError:
    raise SystemExit(1)
finally:
    sock.close()
PY
}

port_reserved_in_run() {
  local port="$1"
  [[ " ${PICKED_HOST_PORTS} " == *" ${port} "* ]]
}

reserve_host_port() {
  local port="$1"
  PICKED_HOST_PORTS+=" ${port}"
}

docker_port_owner() {
  local port="$1"
  have_cmd docker || return 1
  docker ps --filter "publish=${port}" --format '{{.Names}}' 2>/dev/null
}

silo_owns_port() {
  local port="$1"
  [[ -f /etc/default/silo ]] || return 1
  grep -Eq -- "127\\.0\\.0\\.1:${port}" /etc/default/silo || return 1
  if have_systemd && systemctl is-active --quiet silo; then
    return 0
  fi
  pgrep -x silo >/dev/null 2>&1
}

port_owned_by() {
  local port="$1"
  local owner="$2"
  local names
  [[ -n "$owner" ]] || return 1
  if [[ "$owner" == "silo" ]]; then
    silo_owns_port "$port"
    return $?
  fi
  names="$(docker_port_owner "$port" || true)"
  [[ "$names" == *"$owner"* ]]
}

pick_host_port() {
  local preferred="$1"
  local owner="${2:-}"
  local saved="${3:-}"
  local start candidate
  local -a candidates=()

  PICK_HOST_PORT_RESULT=""

  if [[ -n "$saved" ]]; then
    candidates+=("$saved")
  fi
  candidates+=("$preferred")
  start=$((preferred + 1))
  for candidate in $(seq "$start" $((preferred + 50))); do
    candidates+=("$candidate")
  done

  for candidate in "${candidates[@]}"; do
    [[ "$candidate" =~ ^[0-9]+$ ]] || continue
    port_reserved_in_run "$candidate" && continue
    if port_can_bind "$candidate" || port_owned_by "$candidate" "$owner"; then
      if [[ "$candidate" != "$preferred" ]]; then
        warn "Порт ${preferred} занят, беру свободный ${candidate}"
      fi
      reserve_host_port "$candidate"
      PICK_HOST_PORT_RESULT="$candidate"
      return 0
    fi
  done

  die "Не нашёл свободный порт рядом с ${preferred}"
}
