#!/usr/bin/env bash
# Grafana + Prometheus + Mimir, plus Loki/Alloy log collection.

MONITORING_DIR="${MONITORING_DIR:-/opt/vps-monitoring}"

copy_monitoring_tree() {
  local src="$1"
  if [[ "$DRY_RUN" == "1" ]]; then
    info "dry-run: copy monitoring configs to ${MONITORING_DIR}"
    return 0
  fi
  mkdir -p "$MONITORING_DIR"
  cp -a "${src}/." "$MONITORING_DIR/"
}

module_monitoring() {
  info "Поднимаю мониторинг: Grafana, Prometheus, Mimir и сбор логов"
  if ! have_cmd docker; then
    if [[ "$DRY_RUN" == "1" ]]; then
      info "dry-run: docker is required for monitoring"
    else
      die "Для мониторинга нужен Docker. Сначала выполните базовую установку."
    fi
  fi

  local grafana_pass
  grafana_pass="$(ensure_secret GRAFANA_ADMIN_PASSWORD)"

  copy_monitoring_tree "${REPO_ROOT}/monitoring"

  if [[ "$DRY_RUN" != "1" ]]; then
    cat >"${MONITORING_DIR}/.env" <<EOF
GRAFANA_ADMIN_USER=admin
GRAFANA_ADMIN_PASSWORD=${grafana_pass}
HOSTNAME=$(hostname -s)
EOF
    chmod 0600 "${MONITORING_DIR}/.env"
  fi

  if [[ "$DRY_RUN" == "1" ]]; then
    info "dry-run: docker compose up -d in ${MONITORING_DIR}"
  else
    (
      cd "$MONITORING_DIR" || die "Не удалось перейти в ${MONITORING_DIR}"
      docker compose pull
      docker compose up -d
    )
  fi

  if [[ "$DRY_RUN" != "1" ]]; then
    info "Grafana:    http://127.0.0.1:3000  (admin / пароль в ${SECRETS_FILE})"
    info "Prometheus: http://127.0.0.1:9090"
    info "Mimir:      http://127.0.0.1:9009"
    info "Loki:       http://127.0.0.1:3100"
    info "Снаружи сервисы не публикуются. Для доступа: ssh -L 3000:127.0.0.1:3000 root@server"
  fi

  mark_done monitoring
}
