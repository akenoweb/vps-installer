#!/usr/bin/env bash
# PostgreSQL, Redis and ClickHouse bound to localhost.

configure_postgres() {
  if [[ "$DRY_RUN" == "1" ]]; then
    info "dry-run: configure PostgreSQL to listen on localhost"
    return 0
  fi

  local conf_dir=""
  if [[ -d /etc/postgresql ]]; then
    conf_dir="$(find /etc/postgresql -name postgresql.conf 2>/dev/null | head -n1 | xargs -r dirname)"
  fi
  if [[ -z "$conf_dir" ]]; then
    warn "Каталог конфигурации PostgreSQL не найден"
    return 0
  fi

  write_file "${conf_dir}/conf.d/99-vps-bootstrap.conf" 0644 <<'EOF'
listen_addresses = 'localhost'
password_encryption = scram-sha-256
EOF

  service_enable_now postgresql
  service_restart postgresql
}

configure_redis() {
  if [[ "$DRY_RUN" == "1" ]]; then
    info "dry-run: configure Redis with localhost bind and password"
    return 0
  fi

  local pass
  pass="$(ensure_secret REDIS_PASSWORD)"

  if [[ -f /etc/redis/redis.conf ]]; then
    sed -i 's/^bind .*/bind 127.0.0.1 ::1/' /etc/redis/redis.conf
    sed -i 's/^protected-mode .*/protected-mode yes/' /etc/redis/redis.conf
    if grep -q '^requirepass ' /etc/redis/redis.conf; then
      sed -i "s/^requirepass .*/requirepass ${pass}/" /etc/redis/redis.conf
    elif grep -q '^# requirepass ' /etc/redis/redis.conf; then
      sed -i "s/^# requirepass .*/requirepass ${pass}/" /etc/redis/redis.conf
    else
      printf '\nrequirepass %s\n' "$pass" >>/etc/redis/redis.conf
    fi
  fi

  service_enable_now redis-server
  service_restart redis-server
}

configure_clickhouse() {
  if [[ "$DRY_RUN" == "1" ]]; then
    info "dry-run: configure ClickHouse localhost listen and password"
    return 0
  fi

  local pass
  pass="$(ensure_secret CLICKHOUSE_PASSWORD)"

  write_file /etc/clickhouse-server/config.d/99-listen-localhost.xml 0644 <<'EOF'
<clickhouse>
    <listen_host>127.0.0.1</listen_host>
    <listen_host>::1</listen_host>
</clickhouse>
EOF

  local hash
  hash="$(printf '%s' "$pass" | sha256sum | awk '{ print $1 }')"
  cat >/etc/clickhouse-server/users.d/99-default-password.xml <<EOF
<clickhouse>
    <users>
        <default>
            <password remove="1"/>
            <password_sha256_hex>${hash}</password_sha256_hex>
            <networks>
                <ip>127.0.0.1</ip>
                <ip>::1</ip>
            </networks>
        </default>
    </users>
</clickhouse>
EOF
  chmod 0640 /etc/clickhouse-server/users.d/99-default-password.xml
  chown root:clickhouse /etc/clickhouse-server/users.d/99-default-password.xml 2>/dev/null || true

  service_enable_now clickhouse-server
  service_restart clickhouse-server
}

module_databases() {
  info "Ставлю PostgreSQL, Redis и ClickHouse"
  apt_update
  apt_install postgresql postgresql-contrib redis-server

  if [[ "$DRY_RUN" != "1" ]]; then
    install -m 0755 -d /usr/share/keyrings
    curl -fsSL 'https://packages.clickhouse.com/rpm/lts/repodata/repomd.xml.key' \
      | gpg --dearmor --yes -o /usr/share/keyrings/clickhouse-keyring.gpg
    cat >/etc/apt/sources.list.d/clickhouse.list <<EOF
deb [signed-by=/usr/share/keyrings/clickhouse-keyring.gpg arch=${OS_ARCH}] https://packages.clickhouse.com/deb stable main
EOF
  else
    info "dry-run: add ClickHouse apt repository"
  fi

  apt_update
  apt_install clickhouse-server clickhouse-client

  configure_postgres
  configure_redis
  configure_clickhouse

  if [[ "$DRY_RUN" != "1" ]]; then
    info "Пароли Redis и ClickHouse сохранены в ${SECRETS_FILE}"
    info "PostgreSQL слушает localhost, вход через peer/sudo -u postgres psql"
  fi

  mark_done databases
}
