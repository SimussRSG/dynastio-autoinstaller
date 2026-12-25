#!/usr/bin/env bash
# Module: server — Self-healing Dynast.io private server + Let's Encrypt TLS + hardened Nginx

cmd_server_configure_nginx() {
  require_root
  local domain="${1:-${DOMAIN:-}}"
  local local_port="${DYNASTIO_LOCAL_PORT:-8080}"
  local ws_port="${DYNASTIO_WS_UPSTREAM_PORT:-${local_port}}"
  [ -n "${domain}" ] || die "DOMAIN is required"

  heal_port_conflicts
  rm -f /etc/nginx/sites-enabled/default /etc/nginx/conf.d/default.conf 2>/dev/null || true
  render_template \
    "${DYNCTL_HOME}/templates/nginx-dynastio.conf.tmpl" \
    /etc/nginx/conf.d/dynastio.conf \
    "DOMAIN=${domain}" \
    "LOCAL_PORT=${local_port}" \
    "WS_UPSTREAM_PORT=${ws_port}"

  strip_ipv6_if_needed /etc/nginx/conf.d/dynastio.conf
  if ! nginx -t >/dev/null 2>&1; then
    heal_nginx "${domain}"
  else
    if systemctl is-active --quiet nginx; then
      systemctl reload nginx || systemctl restart nginx
    else
      systemctl enable --now nginx
    fi
  fi
  log_ok "Nginx configured for ${domain} (HTTP=${local_port}, WS=${ws_port})"
}

cmd_server_issue_tls() {
  require_root
  local domain="${1:-${DOMAIN:-}}"
  [ -n "${domain}" ] || die "DOMAIN is required"

  heal_tls "${domain}" || die "TLS certificate could not be issued for ${domain}. Ensure DNS A record points to $(detect_public_ipv4) and ports 80/443 are open."
}

cmd_server_install() {
  require_root

  local domain="${DOMAIN:-}"
  local public_ip="${PUBLIC_IP:-}"
  local label="${SERVER_LABEL:-DynastServer}"
  local owner_uid="${OWNER_UID:-}"
  local pin_code="${PIN_CODE:-}"
  local max_players="${MAX_PLAYERS:-50}"
  local announce_time="${ANNOUNCEMENT_TIME:-15}"
  local image="${DYNASTIO_IMAGE:-n0uk/dynast.io-server-private:release}"
  local map_name="${DYNASTIO_MAP:-standard}"
  local preferred_port="${DYNASTIO_LOCAL_PORT:-8080}"

  # Repair any broken .env quoting before reading/updating
  heal_env_files
  heal_docker || die "Docker daemon is unavailable and self-heal could not start it."

  if [ "${NON_INTERACTIVE}" != "1" ]; then
    [ -n "${domain}" ] || read -r -p "SSL Domain (e.g. myserver.duckdns.org): " domain
    [ -n "${label}" ] || read -r -p "Server label (e.g. Simuss-test): " label
    [ -n "${owner_uid}" ] || read -r -p "Owner UID (e.g. google:123...): " owner_uid
    [ -n "${pin_code}" ] || read -r -p "Server PIN code (e.g. 123-456-789): " pin_code
  fi

  [ -n "${domain}" ] || die "DOMAIN is required (set in install.env or --domain)"
  [ -n "${owner_uid}" ] || die "OWNER_UID is required (set in install.env or --uid)"
  [ -n "${pin_code}" ] || die "PIN_CODE is required (set in install.env or --pin)"

  if [ -z "${public_ip}" ]; then
    public_ip="$(detect_public_ipv4)"
  fi
  [ -n "${public_ip}" ] || die "Could not auto-detect PUBLIC_IP; set PUBLIC_IP explicitly."

  # Pick a conflict-free localhost port for the game container
  local local_port
  local_port="$(find_free_local_port "${preferred_port}")"
  if [ "${local_port}" != "${preferred_port}" ]; then
    log_warn "Port 127.0.0.1:${preferred_port} is busy — auto-switching Dynast.io backend to ${local_port}."
  fi
  export DYNASTIO_LOCAL_PORT="${local_port}"
  export DYNASTIO_WS_UPSTREAM_PORT="${local_port}"

  DOMAIN="${domain}"
  cmd_server_issue_tls "${domain}"
  cmd_server_configure_nginx "${domain}"

  log_info "Pulling Docker image ${image}..."
  if ! retry_cmd 3 4 docker pull "${image}"; then
    if docker image inspect "${image}" >/dev/null 2>&1; then
      log_warn "docker pull failed, but local cached image '${image}' exists — continuing with cached image."
    else
      die "Failed to pull Docker image '${image}'."
    fi
  fi

  mkdir -p "${DYNASTIO_DATA}/logs" "${DYNASTIO_DATA}/mods" "${DYNASTIO_DATA}/resource-packs" "${DYNASTIO_ETC}"
  heal_data_sqlite
  heal_server_json "${image}"

  log_info "Updating server.json and /etc/dynastio/server-api.env..."
  python3 - "${domain}" "${public_ip}" "${label}" "${owner_uid}" "${pin_code}" "${max_players}" "${announce_time}" "${local_port}" <<'PY'
import json, pathlib, secrets, shlex, sys

domain, public_ip, label, owner_uid, pin_code, max_players, announce_time, local_port = sys.argv[1:9]
env_path = pathlib.Path("/etc/dynastio/server-api.env")
web_pass = ""
auth_secret = ""
if env_path.is_file():
    for line in env_path.read_text(encoding="utf-8", errors="replace").splitlines():
        if line.startswith("DYNASTIO_WEB_PASSWORD="):
            web_pass = line.split("=", 1)[1].strip().strip("'\"")
        elif line.startswith("DYNASTIO_AUTH_SECRET="):
            auth_secret = line.split("=", 1)[1].strip().strip("'\"")
if not web_pass:
    web_pass = secrets.token_hex(24)
if not auth_secret:
    auth_secret = secrets.token_hex(24)

q = shlex.quote
env_path.write_text(
    f"DYNASTIO_API_URL={q(f'http://127.0.0.1:{local_port}')}\n"
    f"DYNASTIO_LOCAL_PORT={q(str(local_port))}\n"
    f"DYNASTIO_IP={q(public_ip)}\n"
    f"DYNASTIO_SSL_HOST={q(domain)}\n"
    f"DYNASTIO_LABEL={q(label)}\n"
    f"DYNASTIO_UID={q(owner_uid)}\n"
    f"DYNASTIO_PIN_CODE={q(pin_code)}\n"
    f"DYNASTIO_WEB_PASSWORD={q(web_pass)}\n"
    f"DYNASTIO_AUTH_SECRET={q(auth_secret)}\n",
    encoding="utf-8",
)
env_path.chmod(0o600)

srv_path = pathlib.Path("/root/dyn_private/settings/server.json")
d = json.loads(srv_path.read_text(encoding="utf-8"))
srv = d.setdefault("server", {})
srv["ip"] = public_ip
srv["ssl_host"] = domain
srv["port"] = 80
srv["ping_port"] = 80
srv["ssl_port"] = 443
srv["ssl_ping_port"] = 443
srv["connections_limit"] = int(max_players)
srv["announcement_time"] = int(announce_time)
srv["label"] = label
srv["password"] = web_pass
srv["auth_secret"] = auth_secret
srv["pin_code"] = pin_code
srv["uid"] = owner_uid
srv_path.write_text(json.dumps(d, ensure_ascii=False, indent=4) + "\n", encoding="utf-8")
PY

  load_env_file /etc/dynastio/server-api.env

  local attempt=1
  while [ "${attempt}" -le 2 ]; do
    log_info "Starting container dynastio on 127.0.0.1:${local_port} (attempt ${attempt}/2)..."
    docker rm -f dynastio >/dev/null 2>&1 || true
    docker run -d \
      --name dynastio \
      --restart unless-stopped \
      -p "127.0.0.1:${local_port}:80" \
      -e "DYNASTIO_IP=${public_ip}" \
      -e "DYNASTIO_PORT=80" \
      -e "DYNASTIO_PING_PORT=80" \
      -e "DYNASTIO_SSL_HOST=${domain}" \
      -e "DYNASTIO_SSL_PORT=443" \
      -e "DYNASTIO_SSL_PING_PORT=443" \
      -e "DYNASTIO_LABEL=${label}" \
      -e "DYNASTIO_UID=${DYNASTIO_UID}" \
      -e "DYNASTIO_ADMIN=${DYNASTIO_UID}" \
      -e "DYNASTIO_PIN_CODE=${DYNASTIO_PIN_CODE}" \
      -e "DYNASTIO_WEB_PASSWORD=${DYNASTIO_WEB_PASSWORD}" \
      -e "DYNASTIO_CONNECTIONS_LIMIT=${max_players}" \
      -e "DYNASTIO_MAP=${map_name}" \
      -v "${DYNASTIO_DATA}/logs:/var/log" \
      -v "${DYNASTIO_DATA}/data.sqlite:/usr/local/bin/data.sqlite" \
      -v "${DYNASTIO_DATA}/maps:/usr/local/bin/maps" \
      -v "${DYNASTIO_DATA}/mods:/usr/local/bin/mods" \
      -v "${DYNASTIO_DATA}/resource-packs:/usr/local/bin/resource-packs" \
      -v "${DYNASTIO_DATA}/settings:/usr/local/bin/settings" \
      "${image}" \
      /bin/sh -c "/usr/local/bin/dynastio > /var/log/dynastio.log 2>&1" >/dev/null

    # Wait briefly and verify container stayed alive and started listening
    local wait_s=0
    local alive=0
    while [ "${wait_s}" -lt 12 ]; do
      sleep 2
      wait_s=$((wait_s + 2))
      local running
      running="$(docker inspect -f '{{.State.Running}}' dynastio 2>/dev/null || echo false)"
      if [ "${running}" != "true" ]; then
        alive=0
        break
      fi
      alive=1
      if curl -fsS --max-time 2 "http://127.0.0.1:${local_port}/" >/dev/null 2>&1; then
        break
      fi
    done

    if [ "${alive}" -eq 1 ]; then
      log_ok "Dynast.io container started: https://dynast.io/?direct=${domain}:443"
      return 0
    fi

    log_warn "Container dynastio exited early — running self-heal diagnostics..."
    heal_from_log "${DYNASTIO_DATA}/logs/dynastio.log" "${domain}"
    heal_data_sqlite
    heal_server_json "${image}"
    attempt=$((attempt + 1))
  done

  local log_tail
  log_tail="$(tail -n 10 "${DYNASTIO_DATA}/logs/dynastio.log" 2>/dev/null || docker logs --tail 10 dynastio 2>&1 || true)"
  die "Container dynastio failed to stay running after self-heal. Last log lines: ${log_tail}"
}

cmd_server_action() {
  local action="$1"
  shift || true
  case "${action}" in
    install)
      cmd_server_install "$@"
      if [ "${JSON_MODE}" = "1" ]; then
        printf '{"ok":true,"action":"install","domain":%s,"label":%s}\n' "$(json_escape "${DOMAIN:-}")" "$(json_escape "${SERVER_LABEL:-}")"
      fi
      ;;
    nginx)
      cmd_server_configure_nginx "$@"
      if [ "${JSON_MODE}" = "1" ]; then
        printf '{"ok":true,"action":"nginx","domain":%s}\n' "$(json_escape "${1:-${DOMAIN:-}}")"
      fi
      ;;
    tls)
      cmd_server_issue_tls "$@"
      if [ "${JSON_MODE}" = "1" ]; then
        printf '{"ok":true,"action":"tls","domain":%s}\n' "$(json_escape "${1:-${DOMAIN:-}}")"
      fi
      ;;
    start|stop|restart)
      require_root
      if ! docker ps -a --format '{{.Names}}' 2>/dev/null | grep -qx 'dynastio'; then
        if [ "${action}" = "stop" ]; then
          if [ "${JSON_MODE}" = "1" ]; then
            printf '{"ok":true,"action":"stop","running":false}\n'
          else
            log_ok "dynastio already absent/stopped"
          fi
          return 0
        fi
        die "Container 'dynastio' does not exist yet. Run 'dynctl server install' first."
      fi
      docker "${action}" dynastio >/dev/null
      sleep 1
      local running="false"
      [ "$(docker inspect -f '{{.State.Running}}' dynastio 2>/dev/null || echo false)" = "true" ] && running="true"
      if [ "${JSON_MODE}" = "1" ]; then
        printf '{"ok":true,"action":"%s","running":%s}\n' "${action}" "${running}"
      else
        log_ok "dynastio ${action} (running=${running})"
      fi
      ;;
    logs)
      local count="${1:-50}"
      local log_file="${DYNASTIO_DATA}/logs/dynastio.log"
      if [ ! -f "${log_file}" ]; then
        docker logs --tail "${count}" dynastio 2>&1 || die "Log file not found: ${log_file}"
        return 0
      fi
      if [ "${JSON_MODE}" = "1" ]; then
        python3 - "${log_file}" "${count}" <<'PY'
import json, pathlib, sys
p = pathlib.Path(sys.argv[1])
n = max(1, min(int(sys.argv[2]), 2000))
lines = p.read_text(encoding="utf-8", errors="replace").splitlines()[-n:]
print(json.dumps({"ok": True, "file": str(p), "count": len(lines), "lines": lines}, ensure_ascii=False))
PY
      else
        tail -n "${count}" "${log_file}"
      fi
      ;;
    *)
      die "Unknown server action: ${action} (use: install|start|stop|restart|logs|nginx|tls)"
      ;;
  esac
}
