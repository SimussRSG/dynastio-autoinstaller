#!/usr/bin/env bash
# Module: base — idempotent Ubuntu VPS preparation

cmd_base_install() {
  require_root
  local tz="${TIMEZONE:-Europe/Moscow}"
  local swap_size="${SWAP_SIZE:-2G}"
  local gh_user="${GITHUB_USER:-SimussRSG}"

  export DEBIAN_FRONTEND=noninteractive

  log_info "Setting timezone to ${tz}..."
  timedatectl set-timezone "${tz}" || log_warn "Could not set timezone ${tz}"

  log_info "Checking ${swap_size} swapfile..."
  if ! swapon --show | grep -q '/swapfile'; then
    fallocate -l "${swap_size}" /swapfile
    chmod 600 /swapfile
    mkswap /swapfile >/dev/null
    swapon /swapfile
    grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
    log_ok "Swap ${swap_size} enabled"
  else
    log_ok "Swapfile already active"
  fi
  sysctl -w vm.swappiness=10 >/dev/null
  echo 'vm.swappiness=10' > /etc/sysctl.d/99-swappiness.conf

  log_info "Installing base packages (nginx, certbot, ufw, fail2ban, git, gh, jq, sqlite3)..."
  apt-get update -qq
  apt-get install -y -qq \
    ca-certificates curl gnupg lsb-release \
    nginx certbot python3-certbot-nginx \
    ufw fail2ban jq htop unzip sqlite3 python3-venv git gh

  if ! command -v docker >/dev/null 2>&1; then
    log_info "Installing Docker Engine + Compose..."
    curl -fsSL https://get.docker.com | sh
    systemctl enable --now docker
  else
    systemctl enable --now docker
    log_ok "Docker already installed ($(docker --version | awk '{print $3}' | tr -d ','))"
  fi

  log_info "Configuring journald & Docker log rotation..."
  mkdir -p /etc/systemd/journald.conf.d
  cat > /etc/systemd/journald.conf.d/99-limit.conf <<'EOF'
[Journal]
SystemMaxUse=200M
RuntimeMaxUse=100M
EOF
  systemctl restart systemd-journald

  cat > /etc/docker/daemon.json <<'EOF'
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "20m",
    "max-file": "3"
  }
}
EOF
  systemctl restart docker

  log_info "Configuring UFW firewall (22, 80, 443) and fail2ban..."
  ufw default deny incoming >/dev/null
  ufw default allow outgoing >/dev/null
  ufw allow 22/tcp >/dev/null
  ufw allow 80/tcp >/dev/null
  ufw allow 443/tcp >/dev/null
  ufw --force enable >/dev/null
  systemctl enable --now fail2ban nginx

  log_info "Creating standard stack directories..."
  mkdir -p "${STACKS_ROOT}" "${STACKS_ETC}" "${STACKS_VAR}" "${MODULES_STATE_DIR}" \
    "${DYNASTIO_ETC}" /var/www/letsencrypt

  if [ -n "${gh_user}" ]; then
    git config --global user.name "${gh_user}"
    git config --global user.email "${gh_user}@users.noreply.github.com"
    if gh auth status >/dev/null 2>&1; then
      gh auth setup-git || true
    fi
  fi

  log_ok "Base VPS setup complete."
}
