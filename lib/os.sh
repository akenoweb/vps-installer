#!/usr/bin/env bash
# OS detection. First version supports Debian and Ubuntu.

OS_ID=""
OS_VERSION_ID=""
OS_CODENAME=""
OS_ARCH=""
DOCKER_DISTRO=""
export DOCKER_DISTRO

detect_os() {
  if [[ ! -f /etc/os-release ]]; then
    die "Не найден /etc/os-release. Поддерживаются Ubuntu и Debian."
  fi

  # shellcheck disable=SC1091
  . /etc/os-release
  OS_ID="${ID:-}"
  OS_VERSION_ID="${VERSION_ID:-}"
  OS_CODENAME="${VERSION_CODENAME:-${UBUNTU_CODENAME:-}}"
  OS_ARCH="$(dpkg --print-architecture 2>/dev/null || uname -m)"
  export OS_ID OS_VERSION_ID OS_CODENAME OS_ARCH

  case "$OS_ID" in
    ubuntu)
      DOCKER_DISTRO="ubuntu"
      ;;
    debian)
      DOCKER_DISTRO="debian"
      ;;
    *)
      if [[ "${ID_LIKE:-}" == *debian* ]]; then
        warn "Обнаружен производный дистрибутив $OS_ID. Пробую установку как для Debian/Ubuntu."
        if [[ "$OS_ID" == *ubuntu* || "${ID_LIKE:-}" == *ubuntu* ]]; then
          DOCKER_DISTRO="ubuntu"
        else
          DOCKER_DISTRO="debian"
        fi
      else
        die "Сейчас поддерживаются Ubuntu и Debian. Обнаружено: ${PRETTY_NAME:-$OS_ID}"
      fi
      ;;
  esac

  if [[ -z "$OS_CODENAME" ]]; then
    die "Не удалось определить кодовое имя дистрибутива."
  fi

  info "Система: ${PRETTY_NAME:-$OS_ID $OS_VERSION_ID} ($OS_ARCH)"
}

go_arch() {
  case "$(uname -m)" in
    x86_64) echo amd64 ;;
    aarch64 | arm64) echo arm64 ;;
    armv7l) echo armv6l ;;
    i386 | i686) echo 386 ;;
    *) die "Неподдерживаемая архитектура для Go: $(uname -m)" ;;
  esac
}
