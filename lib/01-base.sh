#!/usr/bin/env bash
# Module: base — idempotent, self-healing Ubuntu/Debian VPS preparation

cmd_base_install() {
  require_root
  local tz="${TIMEZONE:-Europe/Moscow}"
  local swap_size="${SWAP_SIZE:-2G}"
  local gh_user="${GITHUB_USER:-SimussRSG}"

  export DEBIAN_FRONTEND=noninteractive

  heal_disk_space
  heal_dns

  log_info "Setting timezone to ${tz}..."
  timedatectl set-timezone "${tz}" 2>/dev/null || log_warn "Could not set timezone ${tz} (continuing)"

  log_info "Checking ${swap_size} swapfile..."
  if ! swapon --show 2>/dev/null | grep -q '/swapfile'; then
    local swap_ok=0
    if fallocate -l "${swap_size}" /swapfile 2>/dev/null; then
      chmod 600 /swapfile
      if mkswap /swapfile >/dev/null 2>&1 && swapon /swapfile 2>/dev/null; then
        swap_ok=1
      fi
    fi
    if [ "${swap_ok}" -eq 0 ]; then
      rm -f /swapfile 2>/dev/null || true
      log_warn "fallocate swap failed — trying dd fallback..."
      local swap_mb
      swap_mb="$(printf '%s' "${swap_size}" | awk '{v=toupper($0); if(v ~ /G$/) print int(v)*1024; else if(v ~ /M$/) print int(v); else print 2048}')"
      if dd if=/dev/zero of=/swapfile bs=1M count="${swap_mb}" status=none 2>/dev/null; then
        chmod 600 /swapfile
        if mkswap /swapfile >/dev/null 2>&1 && swapon /swapfile 2>/dev/null; then
          swap_ok=1
        fi
      fi
    fi
    if [ "${swap_ok}" -eq 1 ]; then
      grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
      log_ok "Swap ${swap_size} enabled"
    else
      rm -f /swapfile 2>/dev/null || true
      log_warn "Swap is not permitted by this VPS kernel (OpenVZ/LXC) — continuing safely."
    fi
  else
    log_ok "Swapfile already active"
  fi
  sysctl -w vm.swappiness=10 >/dev/null 2>&1 || true
  [ -d /etc/sysctl.d ] && echo 'vm.swappiness=10' > /etc/sysctl.d/99-swappiness.conf 2>/dev/null || true

  log_info "Installing base packages (nginx, certbot, ufw, fail2ban, git, jq, sqlite3)..."
  heal_apt
  local core_pkgs=(
    ca-certificates curl gnupg lsb-release
    nginx certbot python3-certbot-nginx
    ufw fail2ban jq htop unzip sqlite3 python3-venv git
  )
  if ! retry_cmd 2 4 apt-get install -y -qq "${core_pkgs[@]}"; then
    log_warn "Package install failed — running apt self-heal and retrying..."
    heal_apt
    apt-get install -y -qq "${core_pkgs[@]}"
  fi

  # Optional GitHub CLI (missing from some older Debian/Ubuntu default repos)
  if ! command -v gh >/dev/null 2>&1; then
    apt-get install -y -qq gh >/dev/null 2>&1 || log_warn "Optional package 'gh' unavailable in default repo (continuing)."
  fi

  if ! command -v docker >/dev/null 2>&1; then
    log_info "Installing Docker Engine + Compose..."
    if ! (curl -fsSL --max-time 60 https://get.docker.com | sh); then
      log_warn "get.docker.com failed (possibly unsupported OS codename) — falling back to docker.io..."
      heal_apt
      apt-get install -y -qq docker.io docker-compose-v2 || apt-get install -y -qq docker.io
    fi
  fi

  log_info "Configuring journald & Docker log rotation..."
  mkdir -p /etc/systemd/journald.conf.d /etc/docker
  cat > /etc/systemd/journald.conf.d/99-limit.conf <<'EOF'
[Journal]
SystemMaxUse=200M
RuntimeMaxUse=100M
EOF
  systemctl restart systemd-journald >/dev/null 2>&1 || log_warn "Could not restart systemd-journald (continuing)"

  cat > /etc/docker/daemon.json <<'EOF'
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "20m",
    "max-file": "3"
  }
}
EOF
  heal_docker

  log_info "Configuring UFW firewall (preserving SSH port + 80, 443) and fail2ban..."
  heal_ufw
  heal_fail2ban
  heal_port_conflicts
  systemctl enable nginx >/dev/null 2>&1 || true

  log_info "Creating standard stack directories..."
  mkdir -p "${STACKS_ROOT}" "${STACKS_ETC}" "${STACKS_VAR}" "${MODULES_STATE_DIR}" \
    "${DYNASTIO_ETC}" /var/www/letsencrypt

  if [ -n "${gh_user}" ] && command -v git >/dev/null 2>&1; then
    git config --global user.name "${gh_user}" 2>/dev/null || true
    git config --global user.email "${gh_user}@users.noreply.github.com" 2>/dev/null || true
    if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
      gh auth setup-git || true
    fi
  fi

  log_ok "Base VPS setup complete."
}
