#!/usr/bin/env bash
# Module: discord-bot-free — Discord Live Status Bot (Free Edition)

MODULE_ID="discord-bot-free"
MODULE_REPO="SimussRSG/dynastio-discord-bot-free"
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
  local env_file="/etc/dynastio/discord-bot-free.env"
  if [ ! -f "${env_file}" ]; then
    cat > "${env_file}" <<EOF
DISCORD_BOT_TOKEN=
STATUS_CHANNEL_ID=
SERVER_LABEL=${SERVER_LABEL:-Dynast.io Server}
SERVER_DOMAIN=${DOMAIN:-}
POLL_INTERVAL_SEC=30
DYNCTL_BIN=/usr/local/bin/dynctl
EOF
    chmod 600 "${env_file}" || true
  fi

  setup_node_systemd_service \
    "dynastio-discord-bot-free" \
    "Dynast.io Discord Status Bot (Free)" \
    "${STACKS_ROOT}/${MODULE_ID}" \
    "src/index.mjs" \
    "${env_file}"

  if [ "${JSON_MODE}" = "1" ]; then
    printf '{"ok":true,"action":"install","module":"%s","env_file":"%s"}\n' "${MODULE_ID}" "${env_file}"
  else
    log_ok "Discord Bot (Free) installed. Configure token in ${env_file} and restart dynastio-discord-bot-free."
  fi
}

module_update() {
  module_install "$@"
}

module_remove() {
  systemctl disable --now dynastio-discord-bot-free.service >/dev/null 2>&1 || true
  rm -f /etc/systemd/system/dynastio-discord-bot-free.service
  systemctl daemon-reload >/dev/null 2>&1 || true
  cmd_module_remove_generic "${MODULE_ID}"
}
