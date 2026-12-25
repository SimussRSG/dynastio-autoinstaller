#!/usr/bin/env bash
# Module: automation — Macros, Dynamic Server State & Player-Join Automation (port 3102)

MODULE_ID="automation"
MODULE_REPO="SimussRSG/dynastio-automation"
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
  local env_file="/etc/dynastio/automation.env"
  if [ ! -f "${env_file}" ]; then
    cat > "${env_file}" <<'EOF'
PORT=3102
HOST=127.0.0.1
PLAYER_STATS_URL=http://127.0.0.1:3101
EOF
    chmod 600 "${env_file}" || true
  fi

  setup_node_systemd_service \
    "dynastio-automation" \
    "Dynast.io Macros & Automation Engine" \
    "${STACKS_ROOT}/${MODULE_ID}" \
    "src/server.mjs" \
    "${env_file}"

  if [ "${JSON_MODE}" = "1" ]; then
    printf '{"ok":true,"action":"install","module":"%s","port":3102}\n' "${MODULE_ID}"
  else
    log_ok "Automation service installed and running on 127.0.0.1:3102."
  fi
}

module_update() {
  module_install "$@"
}

module_remove() {
  systemctl disable --now dynastio-automation.service >/dev/null 2>&1 || true
  rm -f /etc/systemd/system/dynastio-automation.service
  systemctl daemon-reload >/dev/null 2>&1 || true
  cmd_module_remove_generic "${MODULE_ID}"
}
