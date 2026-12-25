#!/usr/bin/env bash
# Module: player-stats — Online Player Collector, Leaderboard API & Webhooks (port 3101)

MODULE_ID="player-stats"
MODULE_REPO="SimussRSG/dynastio-player-stats"
MODULE_EDITION="free"

module_status() {
  cmd_module_status_generic "${MODULE_ID}" "${MODULE_REPO}" "${MODULE_EDITION}"
}

module_install() {
  local prev_json="${JSON_MODE}"
  export JSON_MODE=0
  cmd_module_install_generic "${MODULE_ID}" "${MODULE_REPO}" "${MODULE_EDITION}" >/dev/null
  export JSON_MODE="${prev_json}"

  mkdir -p /etc/dynastio
  local env_file="/etc/dynastio/player-stats.env"
  if [ ! -f "${env_file}" ]; then
    cat > "${env_file}" <<'EOF'
PORT=3101
HOST=127.0.0.1
DYNASTIO_LOG_PATH=/root/dyn_private/dynastio.log
EOF
    chmod 600 "${env_file}" || true
  fi

  setup_node_systemd_service \
    "dynastio-player-stats" \
    "Dynast.io Player Stats & Leaderboard API" \
    "${STACKS_ROOT}/${MODULE_ID}" \
    "src/index.mjs" \
    "${env_file}"

  if [ "${JSON_MODE}" = "1" ]; then
    printf '{"ok":true,"action":"install","module":"%s","port":3101}\n' "${MODULE_ID}"
  else
    log_ok "Player Stats service installed and running on 127.0.0.1:3101."
  fi
}

module_update() {
  module_install "$@"
}

module_remove() {
  systemctl disable --now dynastio-player-stats.service >/dev/null 2>&1 || true
  rm -f /etc/systemd/system/dynastio-player-stats.service
  systemctl daemon-reload >/dev/null 2>&1 || true
  cmd_module_remove_generic "${MODULE_ID}"
}
