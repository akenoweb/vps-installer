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

saved_monitoring_port() {
  local key="$1"
  local value=""
  if [[ -f "${MONITORING_DIR}/.env" ]]; then
    value="$(awk -F= -v k="$key" '$1 == k { print $2; exit }' "${MONITORING_DIR}/.env")"
  fi
  printf '%s' "$value"
}

choose_monitoring_ports() {
  pick_host_port 3000 vps-monitoring-grafana "$(saved_monitoring_port GRAFANA_HOST_PORT)"
  GRAFANA_HOST_PORT="$PICK_HOST_PORT_RESULT"
  pick_host_port 9090 vps-monitoring-prometheus "$(saved_monitoring_port PROMETHEUS_HOST_PORT)"
  PROMETHEUS_HOST_PORT="$PICK_HOST_PORT_RESULT"
  pick_host_port 9009 vps-monitoring-mimir "$(saved_monitoring_port MIMIR_HOST_PORT)"
  MIMIR_HOST_PORT="$PICK_HOST_PORT_RESULT"
  pick_host_port 3100 vps-monitoring-loki "$(saved_monitoring_port LOKI_HOST_PORT)"
  LOKI_HOST_PORT="$PICK_HOST_PORT_RESULT"
  export GRAFANA_HOST_PORT PROMETHEUS_HOST_PORT MIMIR_HOST_PORT LOKI_HOST_PORT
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

  if [[ "$DRY_RUN" == "1" ]]; then
    info "dry-run: pick free localhost ports for Grafana, Prometheus, Mimir and Loki"
    info "dry-run: docker compose up -d in ${MONITORING_DIR}"
    mark_done monitoring
    return 0
  fi

  choose_monitoring_ports

  cat >"${MONITORING_DIR}/.env" <<EOF
GRAFANA_ADMIN_USER=admin
GRAFANA_ADMIN_PASSWORD=${grafana_pass}
GRAFANA_HOST_PORT=${GRAFANA_HOST_PORT}
PROMETHEUS_HOST_PORT=${PROMETHEUS_HOST_PORT}
MIMIR_HOST_PORT=${MIMIR_HOST_PORT}
LOKI_HOST_PORT=${LOKI_HOST_PORT}
HOSTNAME=$(hostname -s)
EOF
  chmod 0600 "${MONITORING_DIR}/.env"

  (
    cd "$MONITORING_DIR" || die "Не удалось перейти в ${MONITORING_DIR}"
    docker compose pull
    docker compose up -d
  )

  info "Grafana:    http://127.0.0.1:${GRAFANA_HOST_PORT}  (admin / пароль в ${SECRETS_FILE})"
  info "Prometheus: http://127.0.0.1:${PROMETHEUS_HOST_PORT}"
  info "Mimir:      http://127.0.0.1:${MIMIR_HOST_PORT}"
  info "Loki:       http://127.0.0.1:${LOKI_HOST_PORT}"
  info "Снаружи сервисы не публикуются. Для доступа: ssh -L ${GRAFANA_HOST_PORT}:127.0.0.1:${GRAFANA_HOST_PORT} root@server"

  mark_done monitoring
}
