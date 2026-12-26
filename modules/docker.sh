#!/usr/bin/env bash
# Official Docker Engine + Compose plugin.

module_docker() {
  info "Ставлю Docker Engine и Compose"
  apt_update
  apt_install ca-certificates curl gnupg

  if [[ "$DRY_RUN" != "1" ]]; then
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL "https://download.docker.com/linux/${DOCKER_DISTRO}/gpg" -o /etc/apt/keyrings/docker.asc
    chmod a+r /etc/apt/keyrings/docker.asc

    cat >/etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/${DOCKER_DISTRO}
Suites: ${OS_CODENAME}
Components: stable
Architectures: ${OS_ARCH}
Signed-By: /etc/apt/keyrings/docker.asc
EOF
  else
    info "dry-run: add Docker apt repository"
  fi

  apt_update

  if [[ "$DRY_RUN" != "1" ]]; then
    local conflicting
    conflicting="$(dpkg --get-selections docker.io docker-compose docker-compose-v2 docker-doc docker-buildx podman-docker containerd runc 2>/dev/null | awk '{print $1}' || true)"
    if [[ -n "$conflicting" ]]; then
      info "Удаляю конфликтующие пакеты Docker из дистрибутива"
      # shellcheck disable=SC2086
      apt-get remove -y $conflicting || true
    fi
  fi

  apt_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  service_enable_now docker

  local user
  while IFS= read -r user; do
    if [[ "$user" == "root" ]]; then
      continue
    fi
    if [[ "$DRY_RUN" == "1" ]]; then
      info "dry-run: usermod -aG docker $user"
    else
      usermod -aG docker "$user"
      info "Пользователь $user добавлен в группу docker. Нужен новый вход в систему."
    fi
  done < <(target_users)

  if [[ "$DRY_RUN" != "1" ]] && have_cmd docker; then
    docker --version || true
    docker compose version || true
  fi

  mark_done docker
}
