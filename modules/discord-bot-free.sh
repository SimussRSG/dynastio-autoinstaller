#!/usr/bin/env bash
# Module: discord-bot-free — ATLANTIS Rust Discord Bot (Status, /role, /badge, Global Chat)

MODULE_ID="discord-bot-free"
MODULE_REPO="SimussRSG/dynastio-discord-bot-free"
MODULE_EDITION="free"

module_status() {
  if [ -x /opt/atlantis-rust/atlantis ]; then
    if [ "${JSON_MODE}" = "1" ]; then
      printf '{"ok":true,"module":"%s","edition":"%s","installed":true,"status":"installed","engine":"atlantis-rust"}\n' \
        "${MODULE_ID}" "${MODULE_EDITION}"
    else
      log_info "Module '${MODULE_ID}' [${MODULE_EDITION}] — status: installed (ATLANTIS Rust)"
    fi
    return 0
  fi
  cmd_module_status_generic "${MODULE_ID}" "${MODULE_REPO}" "${MODULE_EDITION}"
}

module_install() {
  local prev_json="${JSON_MODE}"
  export JSON_MODE=0
  cmd_module_install_generic "${MODULE_ID}" "${MODULE_REPO}" "${MODULE_EDITION}" >/dev/null
  export JSON_MODE="${prev_json}"

  local installer="${STACKS_ROOT}/${MODULE_ID}/deploy/install-atlantis.sh"
  if [ -f "${installer}" ]; then
    chmod +x "${installer}" || true
    bash "${installer}" >/dev/null || die "ATLANTIS Rust installer failed"
    systemctl disable --now dynastio-discord-bot-free.service dynastio-global-chat.service >/dev/null 2>&1 || true
    if [ "${JSON_MODE}" = "1" ]; then
      printf '{"ok":true,"action":"install","module":"%s","engine":"atlantis-rust","env_file":"/etc/atlantis-rust/atlantis.env"}\n' "${MODULE_ID}"
    else
      log_ok "ATLANTIS Rust Discord Bot installed (/etc/atlantis-rust/atlantis.env)."
    fi
    return 0
  fi

  mkdir -p /etc/dynastio
  local env_file="/etc/dynastio/discord-bot-free.env"
  setup_node_systemd_service \
    "dynastio-discord-bot-free" \
    "Dynast.io Discord Status Bot (Free)" \
    "${STACKS_ROOT}/${MODULE_ID}" \
    "src/index.mjs" \
    "${env_file}"
}

module_update() {
  module_install "$@"
}

module_remove() {
  systemctl disable --now atlantis-rust.service atlantis-role.service atlantis-badges.service dynastio-discord-bot-free.service >/dev/null 2>&1 || true
  rm -f /etc/systemd/system/atlantis-rust.service /etc/systemd/system/atlantis-role.service /etc/systemd/system/atlantis-badges.service /etc/systemd/system/dynastio-discord-bot-free.service
  systemctl daemon-reload >/dev/null 2>&1 || true
  rm -rf /opt/atlantis-rust
  cmd_module_remove_generic "${MODULE_ID}"
}
