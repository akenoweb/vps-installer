#!/usr/bin/env bash
# Official Go toolchain plus compilers needed to build cgo projects.

install_go_profile() {
  write_file /etc/profile.d/go.sh 0644 <<'EOF'
# vps-bootstrap go
export PATH="/usr/local/go/bin:${PATH}"
export GOPATH="${GOPATH:-$HOME/go}"
export PATH="${GOPATH}/bin:${PATH}"
EOF

  local user home
  while IFS= read -r user; do
    home="$(user_home "$user")"
    [[ -z "$home" ]] && continue
    # shellcheck disable=SC2016
    append_once "$home/.zshrc" 'export PATH="/usr/local/go/bin:$HOME/go/bin:$PATH"'
    # shellcheck disable=SC2016
    append_once "$home/.bashrc" 'export PATH="/usr/local/go/bin:$HOME/go/bin:$PATH"'
    if [[ "$DRY_RUN" != "1" ]]; then
      mkdir -p "$home/go/bin"
      chown -R "$user:$user" "$home/go" 2>/dev/null || true
      chown "$user:$user" "$home/.zshrc" "$home/.bashrc" 2>/dev/null || true
    fi
  done < <(target_users)
}

module_golang() {
  info "Ставлю инструменты для сборки Go-приложений"
  apt_update
  apt_install build-essential gcc make pkg-config git curl ca-certificates python3

  local version file arch tmp expected actual
  arch="$(go_arch)"

  if [[ "$DRY_RUN" == "1" ]]; then
    info "dry-run: download and install latest stable Go for linux/${arch}"
    install_go_profile
    mark_done golang
    return 0
  fi

  version="$(curl -fsSL 'https://go.dev/VERSION?m=text' | head -n1 | tr -d '\r')"
  [[ "$version" == go* ]] || die "Не удалось получить актуальную версию Go"
  file="${version}.linux-${arch}.tar.gz"
  tmp="$(mktemp -d)"

  info "Скачиваю ${file}"
  curl -fsSL "https://go.dev/dl/${file}" -o "${tmp}/${file}"

  expected="$(curl -fsSL 'https://go.dev/dl/?mode=json' | python3 -c '
import json, sys
filename = sys.argv[1]
releases = json.load(sys.stdin)
for release in releases:
    for item in release.get("files", []):
        if item.get("filename") == filename:
            print(item.get("sha256", ""))
            raise SystemExit(0)
raise SystemExit(1)
' "$file")"
  actual="$(sha256sum "${tmp}/${file}" | awk '{ print $1 }')"
  if [[ -z "$expected" || "$expected" != "$actual" ]]; then
    rm -rf "$tmp"
    die "Контрольная сумма архива Go не совпала"
  fi

  rm -rf /usr/local/go
  tar -C /usr/local -xzf "${tmp}/${file}"
  rm -rf "$tmp"

  install_go_profile
  /usr/local/go/bin/go version
  mark_done golang
}
