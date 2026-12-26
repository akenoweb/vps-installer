#!/usr/bin/env bash
# VPS bootstrap: base tools always, optional stacks by flag or menu.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export REPO_ROOT

# shellcheck source=lib/common.sh
. "${REPO_ROOT}/lib/common.sh"
# shellcheck source=lib/os.sh
. "${REPO_ROOT}/lib/os.sh"
# shellcheck source=modules/base.sh
. "${REPO_ROOT}/modules/base.sh"
# shellcheck source=modules/zsh.sh
. "${REPO_ROOT}/modules/zsh.sh"
# shellcheck source=modules/docker.sh
. "${REPO_ROOT}/modules/docker.sh"
# shellcheck source=modules/firewall.sh
. "${REPO_ROOT}/modules/firewall.sh"
# shellcheck source=modules/journald.sh
. "${REPO_ROOT}/modules/journald.sh"
# shellcheck source=modules/caddy.sh
. "${REPO_ROOT}/modules/caddy.sh"
# shellcheck source=modules/golang.sh
. "${REPO_ROOT}/modules/golang.sh"
# shellcheck source=modules/databases.sh
. "${REPO_ROOT}/modules/databases.sh"
# shellcheck source=modules/monitoring.sh
. "${REPO_ROOT}/modules/monitoring.sh"
# shellcheck source=modules/silo.sh
. "${REPO_ROOT}/modules/silo.sh"

ASSUME_YES=0
SKIP_BASE=0
LIST_ONLY=0
SELECTED=()

# id|title|description
OPTIONAL_GROUPS=(
  "caddy|Caddy|Веб-сервер Caddy на портах 80/443"
  "go|Go|Компиляторы и официальный toolchain для сборки Go"
  "databases|Базы данных|PostgreSQL, Redis, ClickHouse на localhost"
  "monitoring|Мониторинг|Grafana, Prometheus, Mimir и сбор логов сервера"
  "silo|Silo|S3-хранилище, совместимое с MinIO, на localhost"
)

usage() {
  cat <<'EOF'
VPS bootstrap — быстрая первичная настройка пустого сервера.

Использование:
  sudo bash setup.sh                  интерактивное меню
  sudo bash setup.sh --yes            только базовый набор
  sudo bash setup.sh --with caddy,go  база + выбранные наборы
  sudo bash setup.sh --all            база + все наборы
  sudo bash setup.sh --profile web    готовый профиль
  sudo bash setup.sh --list           список наборов и профилей
  bash /opt/vps-bootstrap/install.sh   запустить уже скачанную копию

База ставится всегда:
  zsh + oh-my-zsh, docker, git, htop, mc,
  порты 80/443, journald с ротацией раз в неделю

Наборы:
  caddy         веб-сервер Caddy
  go            сборка Go-приложений
  databases     PostgreSQL, Redis, ClickHouse
  monitoring    Grafana, Prometheus, Mimir, логи
  silo          S3-хранилище Silo, совместимое с MinIO

Профили:
  base          только база
  web           база + caddy
  backend       база + go + databases
  observe       база + monitoring
  full          всё

Флаги:
  --with LIST     наборы через запятую
  --all           все дополнительные наборы
  --profile NAME  профиль
  --skip-base     не повторять базу, только выбранные наборы
  --yes, -y       без вопросов
  --dry-run       показать шаги без изменений
  --user NAME     дополнительно настроить этого пользователя
  --list          список наборов
  --help, -h      эта справка
EOF
}

normalize_group() {
  case "$1" in
    minio) printf 'silo' ;;
    *) printf '%s' "$1" ;;
  esac
}

group_known() {
  local needle="$1"
  local row id
  needle="$(normalize_group "$needle")"
  for row in "${OPTIONAL_GROUPS[@]}"; do
    id="${row%%|*}"
    [[ "$id" == "$needle" ]] && return 0
  done
  return 1
}

add_group() {
  local name="$1"
  local existing
  name="$(normalize_group "$name")"
  group_known "$name" || die "Неизвестный набор: $name"
  for existing in "${SELECTED[@]+"${SELECTED[@]}"}"; do
    [[ "$existing" == "$name" ]] && return 0
  done
  SELECTED+=("$name")
}

parse_with_list() {
  local raw="$1"
  local item
  local items=()
  IFS=',' read -r -a items <<<"$raw"
  for item in "${items[@]}"; do
    item="$(echo "$item" | tr -d '[:space:]')"
    [[ -z "$item" ]] && continue
    add_group "$item"
  done
}

apply_profile() {
  case "$1" in
    base) ;;
    web) add_group caddy ;;
    backend)
      add_group go
      add_group databases
      ;;
    observe) add_group monitoring ;;
    full)
      add_group caddy
      add_group go
      add_group databases
      add_group monitoring
      add_group silo
      ;;
    *) die "Неизвестный профиль: $1" ;;
  esac
}

print_catalog() {
  echo "База (всегда): zsh, oh-my-zsh, docker, git, htop, mc, 80/443, journald"
  echo
  echo "Наборы:"
  local row id title desc
  for row in "${OPTIONAL_GROUPS[@]}"; do
    IFS='|' read -r id title desc <<<"$row"
    printf '  %-12s %s — %s\n' "$id" "$title" "$desc"
  done
  echo
  echo "Профили: base, web, backend, observe, full"
}

interactive_menu() {
  echo
  echo "========================================"
  echo "  Настройка VPS"
  echo "========================================"
  echo "Базовый набор ставится всегда:"
  echo "  zsh + oh-my-zsh, docker, git, htop, mc,"
  echo "  порты 80/443, journald (ротация 7 дней)"
  echo
  echo "Дополнительные наборы:"
  local i=1
  local row id title desc
  for row in "${OPTIONAL_GROUPS[@]}"; do
    IFS='|' read -r id title desc <<<"$row"
    printf '  %d) %-12s %s\n' "$i" "$id" "$desc"
    i=$((i + 1))
  done
  echo "  a) все наборы"
  echo "  Enter) только база"
  echo
  read -r -p "Номера через запятую: " answer
  answer="$(echo "$answer" | tr -d '[:space:]')"
  if [[ -z "$answer" ]]; then
    return 0
  fi
  if [[ "$answer" == "a" || "$answer" == "A" ]]; then
    apply_profile full
    return 0
  fi

  local num
  local nums=()
  IFS=',' read -r -a nums <<<"$answer"
  for num in "${nums[@]}"; do
    if [[ "$num" =~ ^[0-9]+$ ]] && ((num >= 1 && num <= ${#OPTIONAL_GROUPS[@]})); then
      add_group "${OPTIONAL_GROUPS[$((num - 1))]%%|*}"
    else
      die "Неизвестный пункт меню: $num"
    fi
  done
}

run_base() {
  info "=== Базовая настройка ==="
  module_base_packages
  module_zsh
  module_docker
  module_firewall
  module_journald
}

run_selected() {
  local name
  for name in "${SELECTED[@]+"${SELECTED[@]}"}"; do
    info "=== Набор: ${name} ==="
    case "$name" in
      caddy) module_caddy ;;
      go) module_golang ;;
      databases) module_databases ;;
      monitoring) module_monitoring ;;
      silo) module_silo ;;
    esac
  done
}

print_summary() {
  echo
  echo "Готово."
  echo "База: zsh, docker, git, htop, mc, firewall 80/443, journald 7d"
  if [[ "${#SELECTED[@]}" -gt 0 ]]; then
    echo "Дополнительно: ${SELECTED[*]}"
  fi
  echo "Лог: ${LOG_FILE}"
  if [[ -f "$SECRETS_FILE" ]]; then
    echo "Секреты: ${SECRETS_FILE}"
  fi
  echo "Чтобы zsh и группа docker применились, переподключитесь к серверу."
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --help | -h)
      usage
      exit 0
      ;;
    --list)
      LIST_ONLY=1
      shift
      ;;
    --yes | -y)
      ASSUME_YES=1
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      export DRY_RUN
      shift
      ;;
    --skip-base)
      SKIP_BASE=1
      shift
      ;;
    --all)
      apply_profile full
      ASSUME_YES=1
      shift
      ;;
    --with)
      [[ $# -ge 2 ]] || die "Укажите список после --with"
      parse_with_list "$2"
      ASSUME_YES=1
      shift 2
      ;;
    --profile)
      [[ $# -ge 2 ]] || die "Укажите имя профиля после --profile"
      apply_profile "$2"
      ASSUME_YES=1
      shift 2
      ;;
    --user)
      [[ $# -ge 2 ]] || die "Укажите имя пользователя после --user"
      BOOTSTRAP_USER="$2"
      export BOOTSTRAP_USER
      shift 2
      ;;
    *)
      die "Неизвестный аргумент: $1"
      ;;
  esac
done

if [[ "$LIST_ONLY" == "1" ]]; then
  print_catalog
  exit 0
fi

require_root
detect_os
apt_update

if [[ "$ASSUME_YES" != "1" && -t 0 ]]; then
  interactive_menu
elif [[ "$ASSUME_YES" != "1" && "${#SELECTED[@]}" -eq 0 ]]; then
  info "Неинтерактивный запуск без --with: ставлю только базу"
fi

info "Выбранные наборы: ${SELECTED[*]:-нет}"

if [[ "$SKIP_BASE" != "1" ]]; then
  run_base
fi
run_selected
print_summary
