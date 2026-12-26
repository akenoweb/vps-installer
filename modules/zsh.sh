#!/usr/bin/env bash
# Zsh + Oh My Zsh for root and the invoking user.

install_oh_my_zsh_for() {
  local user="$1"
  local home
  home="$(user_home "$user")"
  if [[ -z "$home" || ! -d "$home" ]]; then
    warn "Пропускаю Oh My Zsh: нет домашнего каталога у $user"
    return 0
  fi

  local omz_dir="$home/.oh-my-zsh"
  if [[ -d "$omz_dir" ]]; then
    info "Oh My Zsh уже установлен для $user"
  else
    info "Ставлю Oh My Zsh для $user"
    if [[ "$DRY_RUN" == "1" ]]; then
      info "dry-run: install oh-my-zsh for $user"
    else
      local tmp
      tmp="$(mktemp)"
      curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh -o "$tmp"
      chmod 0755 "$tmp"
      if [[ "$user" == "root" ]]; then
        RUNZSH=no CHSH=no KEEP_ZSHRC=yes sh "$tmp" --unattended
      else
        sudo -u "$user" -H env RUNZSH=no CHSH=no KEEP_ZSHRC=yes sh "$tmp" --unattended
      fi
      rm -f "$tmp"
    fi
  fi

  if [[ "$DRY_RUN" != "1" && -f "$home/.zshrc" ]]; then
    if ! grep -q 'vps-bootstrap zsh' "$home/.zshrc"; then
      cat >>"$home/.zshrc" <<'EOF'

# vps-bootstrap zsh
export LANG="${LANG:-en_US.UTF-8}"
HISTSIZE=10000
SAVEHIST=10000
setopt HIST_IGNORE_DUPS
EOF
    fi
    chown "$user:$user" "$home/.zshrc" 2>/dev/null || true
  fi

  local zsh_path
  zsh_path="$(command -v zsh || true)"
  if [[ -n "$zsh_path" ]]; then
    if [[ "$DRY_RUN" == "1" ]]; then
      info "dry-run: chsh -s $zsh_path $user"
    else
      chsh -s "$zsh_path" "$user" || warn "Не удалось сменить shell для $user"
    fi
  fi
}

module_zsh() {
  info "Настраиваю Zsh и Oh My Zsh"
  apt_install zsh git curl
  local user
  while IFS= read -r user; do
    install_oh_my_zsh_for "$user"
  done < <(target_users)
  mark_done zsh
}
