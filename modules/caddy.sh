#!/usr/bin/env bash
# Caddy from the official Cloudsmith repository.

module_caddy() {
  info "Ставлю веб-сервер Caddy"
  apt_update
  apt_install debian-keyring debian-archive-keyring apt-transport-https curl gnupg

  if [[ "$DRY_RUN" != "1" ]]; then
    curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' \
      | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
    curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' \
      | tee /etc/apt/sources.list.d/caddy-stable.list >/dev/null
    chmod o+r /usr/share/keyrings/caddy-stable-archive-keyring.gpg
    chmod o+r /etc/apt/sources.list.d/caddy-stable.list
  else
    info "dry-run: add Caddy apt repository"
  fi

  apt_update
  apt_install caddy

  if [[ "$DRY_RUN" == "1" ]]; then
    info "dry-run: write default Caddyfile if it is still the package default"
  elif [[ ! -f /etc/caddy/Caddyfile ]] \
    || grep -q 'vps-bootstrap placeholder' /etc/caddy/Caddyfile \
    || grep -q '/usr/share/caddy' /etc/caddy/Caddyfile; then
    cat >/etc/caddy/Caddyfile <<'EOF'
# vps-bootstrap placeholder
# Замените на свой домен, Caddy сам выпустит сертификат Let's Encrypt.
:80 {
	encode gzip
	respond "VPS is ready" 200
}
EOF
  fi

  service_enable_now caddy
  service_restart caddy

  if [[ "$DRY_RUN" != "1" ]]; then
    caddy version || true
    if have_cmd curl; then
      curl -fsS -o /dev/null -w 'Caddy HTTP %{http_code}\n' http://127.0.0.1/ || warn "Caddy пока не ответил на порту 80"
    fi
  fi

  mark_done caddy
}
