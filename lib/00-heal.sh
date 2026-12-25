#!/usr/bin/env bash
# Module: heal — Autonomous self-diagnostics & self-healing engine for dynctl
# Safely detects and repairs known AND unknown VPS installation/runtime failures.

retry_cmd() {
  local max_attempts="${1:-3}"
  local delay_sec="${2:-3}"
  shift 2
  local attempt=1
  local rc=0
  while [ "${attempt}" -le "${max_attempts}" ]; do
    if "$@"; then
      return 0
    fi
    rc=$?
    if [ "${attempt}" -lt "${max_attempts}" ]; then
      log_warn "Command failed (exit ${rc}), retry ${attempt}/${max_attempts} in ${delay_sec}s: $*"
      sleep "${delay_sec}"
      delay_sec=$((delay_sec * 2))
    fi
    attempt=$((attempt + 1))
  done
  return "${rc}"
}

_lock_held() {
  local lock_file="$1"
  [ -e "${lock_file}" ] || return 1
  if command -v fuser >/dev/null 2>&1; then
    fuser "${lock_file}" >/dev/null 2>&1 && return 0 || return 1
  fi
  if command -v lsof >/dev/null 2>&1; then
    lsof "${lock_file}" >/dev/null 2>&1 && return 0 || return 1
  fi
  return 1
}

wait_apt_lock() {
  local timeout="${1:-90}"
  local waited=0
  local locks=(
    /var/lib/dpkg/lock-frontend
    /var/lib/dpkg/lock
    /var/lib/apt/lists/lock
    /var/cache/apt/archives/lock
  )
  while [ "${waited}" -lt "${timeout}" ]; do
    local busy=0
    for lf in "${locks[@]}"; do
      if _lock_held "${lf}"; then
        busy=1
        break
      fi
    done
    if [ "${busy}" -eq 0 ]; then
      return 0
    fi
    if [ "${waited}" -eq 0 ]; then
      log_info "Waiting for apt/dpkg lock (another package manager is running)..."
    fi
    sleep 3
    waited=$((waited + 3))
  done

  # Clear stale locks only when no live apt/dpkg process exists
  if ! pgrep -x 'apt|apt-get|dpkg|unattended-upgr' >/dev/null 2>&1; then
    log_warn "Removing stale apt/dpkg lock files..."
    rm -f "${locks[@]}" 2>/dev/null || true
    dpkg --configure -a >/dev/null 2>&1 || true
  fi
}

heal_disk_space() {
  local avail_kb
  avail_kb="$(df -Pk / 2>/dev/null | awk 'NR==2 {print $4}')"
  avail_kb="${avail_kb:-0}"
  # Cleanup if less than ~2 GB free
  if [ "${avail_kb}" -gt 0 ] && [ "${avail_kb}" -lt 2097152 ]; then
    log_warn "Low disk space (${avail_kb} KB free on /). Running safe cleanup..."
    apt-get clean >/dev/null 2>&1 || true
    rm -rf /var/lib/apt/lists/* >/dev/null 2>&1 || true
    command -v journalctl >/dev/null 2>&1 && journalctl --vacuum-size=100M >/dev/null 2>&1 || true
    command -v docker >/dev/null 2>&1 && docker image prune -f >/dev/null 2>&1 || true
    command -v docker >/dev/null 2>&1 && docker builder prune -f >/dev/null 2>&1 || true
    log_ok "Disk cleanup finished."
  fi
}

heal_dns() {
  if getent hosts github.com >/dev/null 2>&1 && getent hosts deb.debian.org >/dev/null 2>&1 || getent hosts archive.ubuntu.com >/dev/null 2>&1; then
    return 0
  fi
  log_warn "DNS resolution looks broken — configuring fallback resolvers (1.1.1.1, 8.8.8.8)..."
  if [ -d /etc/systemd/resolved.conf.d ] || command -v resolvectl >/dev/null 2>&1; then
    mkdir -p /etc/systemd/resolved.conf.d
    cat > /etc/systemd/resolved.conf.d/99-dynctl-dns.conf <<'EOF'
[Resolve]
DNS=1.1.1.1 8.8.8.8
FallbackDNS=1.0.0.1 8.8.4.4
EOF
    systemctl restart systemd-resolved >/dev/null 2>&1 || true
  fi
  if ! getent hosts github.com >/dev/null 2>&1; then
    if [ -f /etc/resolv.conf ] && [ ! -L /etc/resolv.conf ]; then
      cp -a /etc/resolv.conf "/etc/resolv.conf.dynctl.bak" 2>/dev/null || true
      grep -q '1\.1\.1\.1' /etc/resolv.conf 2>/dev/null || printf '\nnameserver 1.1.1.1\nnameserver 8.8.8.8\n' >> /etc/resolv.conf
    fi
  fi
}

heal_apt() {
  export DEBIAN_FRONTEND=noninteractive
  wait_apt_lock 60
  heal_disk_space
  heal_dns
  log_info "Repairing dpkg/apt state..."
  dpkg --configure -a >/dev/null 2>&1 || true
  apt-get -f install -y -qq >/dev/null 2>&1 || true
  retry_cmd 3 3 apt-get update -qq || {
    log_warn "apt-get update failed; resetting apt lists cache and retrying..."
    rm -rf /var/lib/apt/lists/* >/dev/null 2>&1 || true
    apt-get update -qq
  }
  log_ok "apt/dpkg state healthy."
}

heal_env_files() {
  local py
  py="$(_dynctl_python)" || return 0
  "${py}" - <<'PY'
import pathlib, shlex

for dir_path in ("/etc/dynastio", "/etc/stacks"):
    dp = pathlib.Path(dir_path)
    if not dp.is_dir():
        continue
    for env_file in dp.glob("*.env"):
        try:
            raw = env_file.read_text(encoding="utf-8", errors="replace").replace("\r\n", "\n")
        except Exception:
            continue
        changed = False
        out_lines = []
        for line in raw.splitlines():
            stripped = line.strip()
            if not stripped or stripped.startswith("#") or "=" not in line:
                out_lines.append(line)
                continue
            k, v = line.split("=", 1)
            key = k.strip()
            val = v.strip()
            if not key.replace("_", "").isalnum():
                out_lines.append(line)
                continue
            # If value is already cleanly quoted in matching single/double quotes, keep it
            if len(val) >= 2 and ((val[0] == "'" and val[-1] == "'") or (val[0] == '"' and val[-1] == '"')):
                out_lines.append(f"{key}={val}")
                continue
            # Quote any value with whitespace or shell metacharacters
            if any(ch in val for ch in " \t;&|$()`<>!*?[]{}'\"\\"):
                out_lines.append(f"{key}={shlex.quote(val)}")
                changed = True
            else:
                out_lines.append(f"{key}={val}")
        if changed:
            env_file.write_text("\n".join(out_lines) + "\n", encoding="utf-8")
            print(f"[HEAL] Re-quoted unsafe values in {env_file}")
PY
}

detect_ssh_ports() {
  local ports=("22")
  if command -v sshd >/dev/null 2>&1; then
    while IFS= read -r p; do
      [ -n "${p}" ] && ports+=("${p}")
    done < <(sshd -T 2>/dev/null | awk '/^port / {print $2}')
  fi
  if [ -n "${SSH_CONNECTION:-}" ]; then
    local conn_port
    conn_port="$(printf '%s' "${SSH_CONNECTION}" | awk '{print $4}')"
    [ -n "${conn_port}" ] && ports+=("${conn_port}")
  fi
  printf '%s\n' "${ports[@]}" | grep -E '^[0-9]+$' | sort -un
}

heal_ufw() {
  if ! command -v ufw >/dev/null 2>&1; then
    return 0
  fi
  log_info "Configuring UFW safely (preserving SSH ports)..."
  ufw default deny incoming >/dev/null 2>&1 || true
  ufw default allow outgoing >/dev/null 2>&1 || true
  while IFS= read -r ssh_port; do
    [ -n "${ssh_port}" ] && ufw allow "${ssh_port}/tcp" >/dev/null 2>&1 || true
  done < <(detect_ssh_ports)
  ufw allow 80/tcp >/dev/null 2>&1 || true
  ufw allow 443/tcp >/dev/null 2>&1 || true
  if ! ufw --force enable >/dev/null 2>&1; then
    log_warn "UFW could not be enabled (likely LXC/OpenVZ without netfilter). Continuing safely."
  else
    log_ok "UFW active with SSH, 80, 443 allowed."
  fi
}

heal_fail2ban() {
  if ! command -v fail2ban-server >/dev/null 2>&1; then
    return 0
  fi
  systemctl enable fail2ban >/dev/null 2>&1 || true
  if systemctl restart fail2ban >/dev/null 2>&1 && systemctl is-active --quiet fail2ban; then
    log_ok "fail2ban active."
    return 0
  fi
  log_warn "fail2ban failed to start — applying systemd journal backend fix (Ubuntu 24+/26+)..."
  mkdir -p /etc/fail2ban/jail.d
  cat > /etc/fail2ban/jail.d/99-dynctl-systemd.local <<'EOF'
[DEFAULT]
backend = systemd

[sshd]
enabled = true
backend = systemd
EOF
  systemctl restart fail2ban >/dev/null 2>&1 && log_ok "fail2ban recovered with systemd backend." || log_warn "fail2ban still inactive (non-fatal, continuing)."
}

heal_port_conflicts() {
  local svc
  for svc in apache2 httpd caddy lighttpd nginx-proxy-manager; do
    if systemctl is-active --quiet "${svc}" 2>/dev/null; then
      log_warn "Stopping conflicting web server '${svc}' freeing ports 80/443..."
      systemctl stop "${svc}" >/dev/null 2>&1 || true
      systemctl disable "${svc}" >/dev/null 2>&1 || true
    fi
  done
}

detect_ipv6_support() {
  [ -f /proc/net/if_inet6 ] || return 1
  if grep -qE '^[0-9a-f]{32} ' /proc/net/if_inet6 2>/dev/null; then
    # Ignore pure loopback-only ::1
    if grep -vqE '^00000000000000000000000000000001 ' /proc/net/if_inet6 2>/dev/null; then
      return 0
    fi
  fi
  return 1
}

strip_ipv6_if_needed() {
  local conf_file="$1"
  [ -f "${conf_file}" ] || return 0
  if ! detect_ipv6_support; then
    log_info "IPv6 unavailable on host — removing 'listen [::]' from ${conf_file}."
    sed -i '/listen \[::\]/d' "${conf_file}"
  fi
}

heal_docker() {
  if ! command -v docker >/dev/null 2>&1; then
    log_warn "Docker missing — trying official script, then Ubuntu docker.io fallback..."
    if ! (curl -fsSL --max-time 30 https://get.docker.com | sh); then
      heal_apt
      apt-get install -y -qq docker.io docker-compose-v2 >/dev/null 2>&1 || apt-get install -y -qq docker.io >/dev/null 2>&1 || true
    fi
  fi

  # Validate /etc/docker/daemon.json
  local py
  py="$(_dynctl_python)" || py=""
  if [ -n "${py}" ] && [ -f /etc/docker/daemon.json ]; then
    if ! "${py}" -c 'import json; json.load(open("/etc/docker/daemon.json", encoding="utf-8"))' >/dev/null 2>&1; then
      log_warn "Corrupted /etc/docker/daemon.json detected — backing up and resetting..."
      cp -a /etc/docker/daemon.json "/etc/docker/daemon.json.corrupt.$(date +%s)" 2>/dev/null || true
      cat > /etc/docker/daemon.json <<'EOF'
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "20m",
    "max-file": "3"
  }
}
EOF
    fi
  fi

  systemctl enable --now containerd >/dev/null 2>&1 || true
  systemctl enable --now docker >/dev/null 2>&1 || systemctl restart docker >/dev/null 2>&1 || true
  sleep 2
  if ! docker info >/dev/null 2>&1; then
    log_warn "Docker still unhealthy — trying clean restart without custom daemon.json..."
    [ -f /etc/docker/daemon.json ] && mv /etc/docker/daemon.json "/etc/docker/daemon.json.bak.$(date +%s)" 2>/dev/null || true
    systemctl restart containerd docker >/dev/null 2>&1 || true
    sleep 3
  fi
  if docker info >/dev/null 2>&1; then
    log_ok "Docker daemon healthy."
    return 0
  fi
  log_err "Docker daemon could not start."
  return 1
}

heal_nginx() {
  local domain="${1:-${DOMAIN:-}}"
  command -v nginx >/dev/null 2>&1 || return 1

  heal_port_conflicts
  rm -f /etc/nginx/sites-enabled/default /etc/nginx/conf.d/default.conf 2>/dev/null || true

  local conf="/etc/nginx/conf.d/dynastio.conf"
  strip_ipv6_if_needed "${conf}"

  local test_out=""
  if ! test_out="$(nginx -t 2>&1)"; then
    log_warn "nginx -t failed: $(printf '%s' "${test_out}" | tr '\n' ' ' | cut -c1-200)"
    # Common case: references missing Let's Encrypt certificate
    if printf '%s' "${test_out}" | grep -qiE 'cannot load certificate|fullchain\.pem|privkey\.pem'; then
      if [ -n "${domain}" ]; then
        log_warn "Writing temporary HTTP-only ACME Nginx config for ${domain}..."
        mkdir -p /var/www/letsencrypt
        cat > "${conf}" <<EOF
server {
    listen 80;
    server_name ${domain};

    location ^~ /.well-known/acme-challenge/ {
        root /var/www/letsencrypt;
        try_files \$uri =404;
    }

    location / {
        return 200 "ACME ready\n";
    }
}
EOF
      fi
    elif printf '%s' "${test_out}" | grep -qiE '\[::\]|address family not supported'; then
      sed -i '/listen \[::\]/d' "${conf}" 2>/dev/null || true
    fi
  fi

  nginx -t >/dev/null 2>&1 || return 1
  if systemctl is-active --quiet nginx; then
    systemctl reload nginx >/dev/null 2>&1 || systemctl restart nginx >/dev/null 2>&1
  else
    systemctl enable --now nginx >/dev/null 2>&1 || systemctl restart nginx >/dev/null 2>&1
  fi
  log_ok "Nginx healthy."
}

heal_certbot_locks() {
  if ! pgrep -x 'certbot' >/dev/null 2>&1; then
    rm -f /var/lib/letsencrypt/.certbot.lock /etc/letsencrypt/.certbot.lock /var/log/letsencrypt/.certbot.lock 2>/dev/null || true
  fi
}

heal_tls() {
  local domain="${1:-${DOMAIN:-}}"
  [ -n "${domain}" ] || return 1

  if [ -f "/etc/letsencrypt/live/${domain}/fullchain.pem" ] && [ -f "/etc/letsencrypt/live/${domain}/privkey.pem" ]; then
    if openssl x509 -checkend 86400 -noout -in "/etc/letsencrypt/live/${domain}/fullchain.pem" >/dev/null 2>&1; then
      log_ok "TLS certificate valid for ${domain}"
      return 0
    fi
  fi

  heal_certbot_locks
  heal_port_conflicts

  # Wait for DNS propagation up to 30s
  local tries=0
  while ! getent hosts "${domain}" >/dev/null 2>&1 && [ "${tries}" -lt 6 ]; do
    log_warn "Waiting for DNS record ${domain} (${tries}/6)..."
    sleep 5
    tries=$((tries + 1))
  done

  if ! getent hosts "${domain}" >/dev/null 2>&1; then
    log_err "DNS record for '${domain}' does not resolve yet. Point its A record to this VPS IP ($(detect_public_ipv4)) and retry."
    return 1
  fi

  local resolved_ip vps_ip
  resolved_ip="$(getent ahostsv4 "${domain}" 2>/dev/null | awk 'NR==1{print $1}')"
  vps_ip="$(detect_public_ipv4)"
  if [ -n "${resolved_ip}" ] && [ -n "${vps_ip}" ] && [ "${resolved_ip}" != "${vps_ip}" ]; then
    log_warn "DNS mismatch: ${domain} -> ${resolved_ip}, but this VPS IP is ${vps_ip}!"
  fi

  mkdir -p /var/www/letsencrypt
  cat > /etc/nginx/conf.d/dynastio.conf <<EOF
server {
    listen 80;
    server_name ${domain};

    location ^~ /.well-known/acme-challenge/ {
        root /var/www/letsencrypt;
        try_files \$uri =404;
    }

    location / {
        return 200 "ACME ready\n";
    }
}
EOF
  heal_nginx "${domain}" || true

  log_info "Attempting Let's Encrypt webroot certificate for ${domain}..."
  if certbot certonly --webroot -w /var/www/letsencrypt \
    -d "${domain}" \
    --non-interactive --agree-tos --register-unsafely-without-email --keep-until-expiring; then
    log_ok "TLS certificate issued via webroot."
    return 0
  fi

  log_warn "Webroot challenge failed — falling back to standalone Certbot challenge..."
  heal_certbot_locks
  systemctl stop nginx >/dev/null 2>&1 || true
  local sb_rc=0
  certbot certonly --standalone -d "${domain}" \
    --non-interactive --agree-tos --register-unsafely-without-email --keep-until-expiring || sb_rc=$?
  systemctl start nginx >/dev/null 2>&1 || true
  if [ "${sb_rc}" -eq 0 ] && [ -f "/etc/letsencrypt/live/${domain}/fullchain.pem" ]; then
    log_ok "TLS certificate issued via standalone fallback."
    return 0
  fi
  log_err "Both webroot and standalone TLS issuance failed for ${domain}."
  return 1
}

heal_data_sqlite() {
  mkdir -p "${DYNASTIO_DATA}"
  if [ -d "${DYNASTIO_DATA}/data.sqlite" ]; then
    log_warn "${DYNASTIO_DATA}/data.sqlite is a directory (Docker mount bug) — moving aside and recreating file..."
    mv "${DYNASTIO_DATA}/data.sqlite" "${DYNASTIO_DATA}/data.sqlite.dir-backup.$(date +%s)"
  fi
  [ -f "${DYNASTIO_DATA}/data.sqlite" ] || touch "${DYNASTIO_DATA}/data.sqlite"
}

heal_server_json() {
  local image="${1:-${DYNASTIO_IMAGE:-n0uk/dynast.io-server-private:release}}"
  local srv_path="${DYNASTIO_DATA}/settings/server.json"
  local needs_seed=0

  if [ ! -f "${srv_path}" ]; then
    needs_seed=1
  else
    local py
    py="$(_dynctl_python)" || py=""
    if [ -n "${py}" ] && ! "${py}" -c "import json,sys; json.load(open(sys.argv[1], encoding='utf-8'))" "${srv_path}" >/dev/null 2>&1; then
      log_warn "Corrupted ${srv_path} detected — backing up and re-seeding from image..."
      cp -a "${srv_path}" "${srv_path}.corrupt.$(date +%s)" 2>/dev/null || true
      needs_seed=1
    fi
  fi

  # Also repair nested settings/settings/server.json bug from older dynctl
  if [ ! -f "${srv_path}" ] && [ -f "${DYNASTIO_DATA}/settings/settings/server.json" ]; then
    log_warn "Flattening nested settings/settings directory..."
    cp -a "${DYNASTIO_DATA}/settings/settings/." "${DYNASTIO_DATA}/settings/"
    rm -rf "${DYNASTIO_DATA}/settings/settings"
    needs_seed=0
  fi

  if [ "${needs_seed}" -eq 1 ]; then
    log_info "Seeding clean settings and maps from ${image}..."
    mkdir -p "${DYNASTIO_DATA}/settings" "${DYNASTIO_DATA}/maps"
    docker rm -f dynastio_seed >/dev/null 2>&1 || true
    docker create --name dynastio_seed "${image}" >/dev/null
    docker cp dynastio_seed:/usr/local/bin/settings/. "${DYNASTIO_DATA}/settings/"
    if [ ! -d "${DYNASTIO_DATA}/maps" ] || [ -z "$(ls -A "${DYNASTIO_DATA}/maps" 2>/dev/null || true)" ]; then
      docker cp dynastio_seed:/usr/local/bin/maps/. "${DYNASTIO_DATA}/maps/"
    fi
    docker rm -f dynastio_seed >/dev/null 2>&1 || true
  fi
}

find_free_local_port() {
  local preferred="${1:-8080}"
  local py
  py="$(_dynctl_python)" || { printf '%s' "${preferred}"; return 0; }
  "${py}" - "${preferred}" <<'PY'
import socket, subprocess, sys

preferred = int(sys.argv[1])

def owned_by_dynastio(port):
    try:
        out = subprocess.check_output(
            ["docker", "port", "dynastio"], text=True, stderr=subprocess.DEVNULL
        )
        return f":{port}" in out
    except Exception:
        return False

def port_free(port):
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        s.bind(("127.0.0.1", port))
        return True
    except OSError:
        return False
    finally:
        s.close()

if port_free(preferred) or owned_by_dynastio(preferred):
    print(preferred)
    sys.exit(0)

for p in range(preferred + 1, preferred + 20):
    if port_free(p):
        print(p)
        sys.exit(0)

print(preferred)
PY
}

heal_container() {
  heal_env_files
  heal_docker || return 1
  heal_data_sqlite
  heal_server_json "${DYNASTIO_IMAGE:-n0uk/dynast.io-server-private:release}"

  mkdir -p "${DYNASTIO_DATA}/logs" "${DYNASTIO_DATA}/mods" "${DYNASTIO_DATA}/resource-packs"

  if docker ps -a --format '{{.Names}}' 2>/dev/null | grep -qx 'dynastio'; then
    local running
    running="$(docker inspect -f '{{.State.Running}}' dynastio 2>/dev/null || echo false)"
    if [ "${running}" != "true" ]; then
      log_warn "Container 'dynastio' is not running — attempting restart..."
      docker start dynastio >/dev/null 2>&1 || true
      sleep 3
    fi
  fi
}

heal_from_log() {
  local log_file="$1"
  local domain="${2:-${DOMAIN:-}}"
  local actions=()

  if [ ! -f "${log_file}" ]; then
    log_warn "No log file provided; running generic baseline self-heal..."
    heal_apt || true
    heal_env_files || true
    heal_docker || true
    heal_nginx "${domain}" || true
    return 0
  fi

  local content
  content="$(tail -n 200 "${log_file}" 2>/dev/null || true)"

  if printf '%s' "${content}" | grep -qiE 'could not get lock|dpkg was interrupted|unmet dependencies|apt-get|e: unable to locate'; then
    log_warn "[AUTO-HEAL] Detected package manager issue — repairing apt/dpkg..."
    heal_apt || true
    actions+=("apt")
  fi

  if printf '%s' "${content}" | grep -qiE 'no space left on device|enospc'; then
    log_warn "[AUTO-HEAL] Detected low disk space — cleaning safe caches..."
    heal_disk_space || true
    actions+=("disk")
  fi

  if printf '%s' "${content}" | grep -qiE 'temporary failure in name resolution|could not resolve host|dns'; then
    log_warn "[AUTO-HEAL] Detected DNS issue — configuring fallback DNS..."
    heal_dns || true
    actions+=("dns")
  fi

  if printf '%s' "${content}" | grep -qiE 'command not found|server-api\.env|install\.env'; then
    log_warn "[AUTO-HEAL] Detected broken .env quoting — re-quoting env files..."
    heal_env_files || true
    actions+=("env")
  fi

  if printf '%s' "${content}" | grep -qiE 'address already in use|port is already allocated|bind\(\) to \[::\]|address family not supported'; then
    log_warn "[AUTO-HEAL] Detected port/IPv6 conflict — freeing ports and fixing nginx..."
    heal_port_conflicts || true
    heal_nginx "${domain}" || true
    actions+=("ports/nginx")
  fi

  if printf '%s' "${content}" | grep -qiE 'cannot connect to the docker daemon|daemon\.json|docker\.sock|error response from daemon|n0uk/dynast'; then
    log_warn "[AUTO-HEAL] Detected Docker issue — repairing Docker daemon..."
    heal_docker || true
    actions+=("docker")
  fi

  if printf '%s' "${content}" | grep -qiE 'fullchain\.pem|privkey\.pem|certbot|acme|tls|ssl'; then
    log_warn "[AUTO-HEAL] Detected TLS/Certbot issue — repairing certificates..."
    heal_certbot_locks || true
    if [ -n "${domain}" ]; then
      heal_tls "${domain}" || true
    fi
    heal_nginx "${domain}" || true
    actions+=("tls")
  fi

  if printf '%s' "${content}" | grep -qiE 'is a directory|data\.sqlite|jsondecodeerror|server\.json'; then
    log_warn "[AUTO-HEAL] Detected data.sqlite / server.json issue — repairing..."
    heal_data_sqlite || true
    heal_server_json || true
    actions+=("data")
  fi

  if printf '%s' "${content}" | grep -qiE 'fail2ban'; then
    log_warn "[AUTO-HEAL] Detected fail2ban issue — switching to systemd backend..."
    heal_fail2ban || true
    actions+=("fail2ban")
  fi

  if printf '%s' "${content}" | grep -qiE 'swap|fallocate'; then
    log_warn "[AUTO-HEAL] Detected swap error (will use dd/skip fallback on retry)."
    actions+=("swap")
  fi

  # Unknown error fallback: run safe universal repairs so retry has the best chance
  if [ "${#actions[@]}" -eq 0 ]; then
    log_warn "[AUTO-HEAL] Unknown error signature — running universal safe recovery (env + disk + dns + apt + docker + nginx + data)..."
    heal_disk_space || true
    heal_dns || true
    heal_env_files || true
    heal_apt || true
    heal_docker || true
    heal_port_conflicts || true
    heal_nginx "${domain}" || true
    heal_data_sqlite || true
    heal_server_json || true
    actions+=("universal")
  fi

  log_ok "[AUTO-HEAL] Applied repairs: ${actions[*]}"
}

cmd_heal() {
  require_root
  local target="${1:-all}"
  shift || true
  local log_file=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --log-file)
        log_file="${2:-}"
        shift 2
        ;;
      *)
        shift
        ;;
    esac
  done

  log_info "Running self-heal target='${target}'..."
  case "${target}" in
    apt) heal_apt ;;
    dns) heal_dns ;;
    disk) heal_disk_space ;;
    env) heal_env_files ;;
    docker) heal_docker ;;
    ufw) heal_ufw ;;
    fail2ban) heal_fail2ban ;;
    nginx) heal_nginx "${DOMAIN:-}" ;;
    tls) heal_tls "${DOMAIN:-}" ;;
    container|server)
      [ -n "${log_file}" ] && heal_from_log "${log_file}" "${DOMAIN:-}" || true
      heal_container "${DOMAIN:-}"
      heal_nginx "${DOMAIN:-}" || true
      ;;
    base)
      [ -n "${log_file}" ] && heal_from_log "${log_file}" "${DOMAIN:-}" || true
      heal_apt
      heal_docker
      heal_fail2ban
      heal_ufw
      ;;
    verify)
      heal_env_files
      heal_docker || true
      heal_fail2ban || true
      heal_ufw || true
      heal_nginx "${DOMAIN:-}" || true
      heal_container "${DOMAIN:-}" || true
      ;;
    auto)
      heal_from_log "${log_file}" "${DOMAIN:-}"
      ;;
    all|*)
      [ -n "${log_file}" ] && heal_from_log "${log_file}" "${DOMAIN:-}" || true
      heal_disk_space
      heal_dns
      heal_env_files
      heal_apt
      heal_docker
      heal_fail2ban
      heal_ufw
      heal_nginx "${DOMAIN:-}" || true
      heal_container "${DOMAIN:-}" || true
      ;;
  esac

  if [ "${JSON_MODE}" = "1" ]; then
    printf '{"ok":true,"action":"heal","target":%s}\n' "$(json_escape "${target}")"
  else
    log_ok "Self-heal '${target}' finished."
  fi
}
