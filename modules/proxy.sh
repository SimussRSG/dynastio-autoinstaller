#!/usr/bin/env bash
# Module slot: proxy (Rust WebSocket Badge/Role Proxy on 127.0.0.1:8090)

STATE_FILE="${MODULES_STATE_DIR}/proxy.installed"

module_status() {
  local installed="false"
  [ -f "${STATE_FILE}" ] && installed="true"
  if [ "${JSON_MODE}" = "1" ]; then
    printf '{"module":"proxy","installed":%s,"status":"planned","repo":"SimussRSG/dynastio-badge-proxy"}\n' "${installed}"
  else
    log_info "Module 'proxy' — status: planned (repo: SimussRSG/dynastio-badge-proxy)"
  fi
}

module_install() {
  die "Module 'proxy' is a reserved plugin slot. Create repo SimussRSG/dynastio-badge-proxy and wire install here."
}

module_update() {
  die "Module 'proxy' is not installed yet."
}

module_remove() {
  require_root
  rm -f "${STATE_FILE}"
  log_ok "Module 'proxy' state removed."
}
