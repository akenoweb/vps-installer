#!/usr/bin/env bash
# Remote bootstrap: download this repo and run setup.sh.
set -euo pipefail

DEFAULT_REPO_URL="https://github.com/akenoweb/vps-installer.git"
INSTALL_DIR="${VPS_BOOTSTRAP_DIR:-/opt/vps-bootstrap}"
REPO_URL="${VPS_BOOTSTRAP_REPO:-$DEFAULT_REPO_URL}"
BRANCH="${VPS_BOOTSTRAP_BRANCH:-main}"
UPDATE=1
SETUP_ARGS=()
SCRIPT_PATH="${BASH_SOURCE[0]:-}"
SCRIPT_DIR=""
if [[ -n "$SCRIPT_PATH" && -f "$SCRIPT_PATH" ]]; then
  SCRIPT_DIR="$(cd "$(dirname "$SCRIPT_PATH")" && pwd)"
fi

usage() {
  cat <<'EOF'
Удалённый запуск VPS bootstrap по ссылке.

Публичный репозиторий:
  bash <(curl -fsSL https://raw.githubusercontent.com/akenoweb/vps-installer/main/install.sh)

Приватный репозиторий, после deploy key на сервере:
  git clone git@github.com:akenoweb/vps-installer.git /opt/vps-bootstrap
  bash /opt/vps-bootstrap/install.sh

Приватный репозиторий через token:
  GITHUB_TOKEN=... bash <(curl -fsSL -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github.raw" https://api.github.com/repos/akenoweb/vps-installer/contents/install.sh?ref=main)

С флагами:
  bash /opt/vps-bootstrap/install.sh --yes
  bash /opt/vps-bootstrap/install.sh --with caddy,go,silo

Скрипт сам скачает репозиторий в /opt/vps-bootstrap и запустит setup.sh.
Вручную клонировать ничего не нужно.

Флаги:
  --repo URL      git-ссылка, если её ещё нет в DEFAULT_REPO_URL
  --branch NAME   ветка, по умолчанию main
  --dir PATH      куда скачать, по умолчанию /opt/vps-bootstrap
  --no-update     не обновлять уже скачанную копию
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
    die "Запустите от root. На пустой VPS вы уже root; иначе: curl ... | sudo bash"
  fi
}

have_cmd() {
  command -v "$1" >/dev/null 2>&1
}

apt_install() {
  export DEBIAN_FRONTEND=noninteractive
  apt-get -o DPkg::Lock::Timeout=180 update -y
  apt-get -o DPkg::Lock::Timeout=180 install -y --no-install-recommends "$@"
}

ensure_fetch_tools() {
  local need=()
  have_cmd curl || need+=(curl)
  have_cmd tar || need+=(tar)
  have_cmd git || need+=(git)
  if [[ "${#need[@]}" -gt 0 ]] || ! have_cmd update-ca-certificates; then
    info "Ставлю curl, git, tar и ca-certificates"
    apt_install ca-certificates curl git tar
  fi
}

github_tarball_url() {
  local url="$1"
  local owner repo
  if [[ "$url" =~ github\.com[:/]([^/]+)/([^/.]+)(\.git)?$ ]]; then
    owner="${BASH_REMATCH[1]}"
    repo="${BASH_REMATCH[2]}"
    printf 'https://github.com/%s/%s/archive/refs/heads/%s.tar.gz\n' "$owner" "$repo" "$BRANCH"
    return 0
  fi
  return 1
}

github_https_url() {
  local url="$1"
  local owner repo
  if [[ "$url" =~ github\.com[:/]([^/]+)/([^/.]+)(\.git)?$ ]]; then
    owner="${BASH_REMATCH[1]}"
    repo="${BASH_REMATCH[2]}"
    printf 'https://github.com/%s/%s.git\n' "$owner" "$repo"
    return 0
  fi
  return 1
}

auth_clone_url() {
  local url="$1"
  local https_url
  if [[ -n "${GITHUB_TOKEN:-}" ]] && https_url="$(github_https_url "$url")"; then
    printf 'https://x-access-token:%s@github.com/%s\n' "$GITHUB_TOKEN" "${https_url#https://github.com/}"
    return 0
  fi
  printf '%s\n' "$url"
}

download_tarball() {
  local url="$1"
  local tarball_url tmp
  local curl_args=(-fsSL)
  tarball_url="$(github_tarball_url "$url")" || return 1
  if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    curl_args+=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
  fi
  tmp="$(mktemp -d)"
  info "Скачиваю архив репозитория"
  if ! curl "${curl_args[@]}" "$tarball_url" -o "${tmp}/repo.tar.gz"; then
    rm -rf "$tmp"
    return 1
  fi
  rm -rf "$INSTALL_DIR"
  mkdir -p "$INSTALL_DIR"
  tar -xzf "${tmp}/repo.tar.gz" -C "$INSTALL_DIR" --strip-components=1
  rm -rf "$tmp"
}

clone_repo() {
  local url="$1"
  local clone_url
  clone_url="$(auth_clone_url "$url")"
  info "Скачиваю ${url} в ${INSTALL_DIR}"
  rm -rf "$INSTALL_DIR"
  git clone --depth 1 --branch "$BRANCH" "$clone_url" "$INSTALL_DIR"
  git -C "$INSTALL_DIR" remote set-url origin "$url"
}

sync_repo() {
  local url="$1"
  ensure_fetch_tools

  if [[ "$UPDATE" == "1" && -d "${INSTALL_DIR}/.git" ]]; then
    info "Обновляю ${INSTALL_DIR}"
    git -C "$INSTALL_DIR" remote set-url origin "$(auth_clone_url "$url")"
    git -C "$INSTALL_DIR" fetch --depth 1 origin "$BRANCH"
    git -C "$INSTALL_DIR" checkout -B "$BRANCH" "origin/${BRANCH}"
    git -C "$INSTALL_DIR" remote set-url origin "$url"
    return 0
  fi

  if [[ "$UPDATE" != "1" && -f "${INSTALL_DIR}/setup.sh" ]]; then
    return 0
  fi

  if [[ "$url" != git@* ]] && download_tarball "$url"; then
    return 0
  fi

  clone_repo "$url"
}

tty_available() {
  { exec 3</dev/tty; } 2>/dev/null || return 1
  exec 3<&-
  return 0
}

run_setup() {
  local setup="$1"
  shift
  if [[ ! -t 0 ]] && tty_available; then
    bash "$setup" "$@" </dev/tty
  else
    bash "$setup" "$@"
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

# Local checkout: setup.sh is next to this script.
if [[ -n "$SCRIPT_DIR" && -f "${SCRIPT_DIR}/setup.sh" && -z "${VPS_BOOTSTRAP_REPO:-}" && "$REPO_URL" == "$DEFAULT_REPO_URL" ]]; then
  if [[ "$UPDATE" == "1" && -d "${SCRIPT_DIR}/.git" ]]; then
    ensure_fetch_tools
    info "Обновляю локальную копию ${SCRIPT_DIR}"
    git -C "$SCRIPT_DIR" pull --ff-only || info "Не удалось обновить репозиторий, запускаю текущую локальную копию"
  fi
  run_setup "${SCRIPT_DIR}/setup.sh" "${SETUP_ARGS[@]+"${SETUP_ARGS[@]}"}"
  exit 0
fi

if [[ -z "$REPO_URL" ]]; then
  die "Нет git-ссылки. Укажите DEFAULT_REPO_URL в install.sh или запустите с --repo <GIT_URL>"
fi

sync_repo "$REPO_URL"
run_setup "${INSTALL_DIR}/setup.sh" "${SETUP_ARGS[@]+"${SETUP_ARGS[@]}"}"
