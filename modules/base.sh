#!/usr/bin/env bash
# Base packages needed on a bare OS before anything else.

module_base_packages() {
  info "Ставлю базовые пакеты пустой ОС"
  apt_update
  apt_install \
    psmisc \
    apt-transport-https \
    ca-certificates \
    curl \
    gnupg \
    lsb-release \
    software-properties-common \
    locales \
    openssl \
    sudo \
    unzip \
    wget \
    iproute2 \
    netcat-openbsd \
    python3 \
    git \
    htop \
    mc \
    zsh \
    jq

  if [[ "$DRY_RUN" != "1" ]]; then
    locale-gen en_US.UTF-8 >/dev/null 2>&1 || true
    locale-gen ru_RU.UTF-8 >/dev/null 2>&1 || true
    update-locale LANG=en_US.UTF-8 >/dev/null 2>&1 || true
  fi

  mark_done base_packages
}
