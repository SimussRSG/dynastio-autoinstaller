#!/usr/bin/env bash
# Module slot: player-stats (Online Collector & Discord Status Webhook)

STATE_FILE="${MODULES_STATE_DIR}/player-stats.installed"

module_status() {
  local installed="false"
  [ -f "${STATE_FILE}" ] && installed="true"
  if [ "${JSON_MODE}" = "1" ]; then
    printf '{"module":"player-stats","installed":%s,"status":"planned","repo":"SimussRSG/dynastio-player-stats"}\n' "${installed}"
  else
    log_info "Module 'player-stats' — status: planned (repo: SimussRSG/dynastio-player-stats)"
  fi
}

module_install() {
  die "Module 'player-stats' is a reserved plugin slot. Create repo SimussRSG/dynastio-player-stats and wire install here."
}

module_update() {
  die "Module 'player-stats' is not installed yet."
}

module_remove() {
  require_root
  rm -f "${STATE_FILE}"
  log_ok "Module 'player-stats' state removed."
}
