#!/usr/bin/env bash
# Clone or update this repo from a git URL, then run setup.sh.
set -euo pipefail

INSTALL_DIR="${VPS_BOOTSTRAP_DIR:-/opt/vps-bootstrap}"
REPO_URL="${VPS_BOOTSTRAP_REPO:-}"
BRANCH="${VPS_BOOTSTRAP_BRANCH:-main}"
UPDATE=1
SETUP_ARGS=()
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat <<'EOF'
Установка VPS bootstrap по git-ссылке.

На пустом сервере, от root:
  apt-get update && apt-get install -y git ca-certificates
  git clone <GIT_URL> /opt/vps-bootstrap
  bash /opt/vps-bootstrap/install.sh

Или одной командой, если git уже есть:
  bash /opt/vps-bootstrap/install.sh --repo <GIT_URL>

Повторный запуск обновляет код из git и снова вызывает setup.sh:
  bash /opt/vps-bootstrap/install.sh --yes
  bash /opt/vps-bootstrap/install.sh --with caddy,go

Флаги:
  --repo URL      git-ссылка на репозиторий
  --branch NAME   ветка, по умолчанию main
  --dir PATH      куда клонировать, по умолчанию /opt/vps-bootstrap
  --no-update     не делать git pull перед запуском
  --help, -h      эта справка

Остальные аргументы передаются в setup.sh:
  --yes, --with, --all, --profile, --dry-run, --list, --user
EOF
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

info() {
  printf '%s\n' "$*"
}

require_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    die "Запустите от root: sudo bash install.sh"
  fi
}

ensure_git() {
  if command -v git >/dev/null 2>&1; then
    return 0
  fi
  info "Git не найден, ставлю git и ca-certificates"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -y
  apt-get install -y --no-install-recommends git ca-certificates
}

sync_repo() {
  local url="$1"
  ensure_git

  if [[ -d "${INSTALL_DIR}/.git" ]]; then
    info "Обновляю ${INSTALL_DIR} из ${url}"
    git -C "$INSTALL_DIR" remote set-url origin "$url"
    git -C "$INSTALL_DIR" fetch --depth 1 origin "$BRANCH"
    git -C "$INSTALL_DIR" checkout -B "$BRANCH" "origin/${BRANCH}"
  else
    info "Клонирую ${url} в ${INSTALL_DIR}"
    rm -rf "$INSTALL_DIR"
    git clone --depth 1 --branch "$BRANCH" "$url" "$INSTALL_DIR"
  fi
}

update_existing_checkout() {
  local dir="$1"
  if [[ "$UPDATE" != "1" ]]; then
    return 0
  fi
  if [[ ! -d "${dir}/.git" ]]; then
    return 0
  fi
  ensure_git
  info "Обновляю локальную копию ${dir}"
  if ! git -C "$dir" pull --ff-only; then
    info "Не удалось обновить репозиторий, запускаю текущую локальную копию"
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --help | -h)
      usage
      exit 0
      ;;
    --repo)
      [[ $# -ge 2 ]] || die "Укажите git-ссылку после --repo"
      REPO_URL="$2"
      shift 2
      ;;
    --branch)
      [[ $# -ge 2 ]] || die "Укажите ветку после --branch"
      BRANCH="$2"
      shift 2
      ;;
    --dir)
      [[ $# -ge 2 ]] || die "Укажите каталог после --dir"
      INSTALL_DIR="$2"
      shift 2
      ;;
    --no-update)
      UPDATE=0
      shift
      ;;
    *)
      SETUP_ARGS+=("$1")
      shift
      ;;
  esac
done

require_root

if [[ -n "$REPO_URL" ]]; then
  sync_repo "$REPO_URL"
  exec bash "${INSTALL_DIR}/setup.sh" "${SETUP_ARGS[@]+"${SETUP_ARGS[@]}"}"
fi

if [[ -f "${SCRIPT_DIR}/setup.sh" ]]; then
  update_existing_checkout "$SCRIPT_DIR"
  exec bash "${SCRIPT_DIR}/setup.sh" "${SETUP_ARGS[@]+"${SETUP_ARGS[@]}"}"
fi

if [[ -f "${INSTALL_DIR}/setup.sh" ]]; then
  update_existing_checkout "$INSTALL_DIR"
  exec bash "${INSTALL_DIR}/setup.sh" "${SETUP_ARGS[@]+"${SETUP_ARGS[@]}"}"
fi

die "Укажите git-ссылку: bash install.sh --repo <GIT_URL>"
