#!/usr/bin/env bash
# Module slot: discord-bot (Discord Admin, /role, /badge, Status & Logs Bot)

STATE_FILE="${MODULES_STATE_DIR}/discord-bot.installed"

module_status() {
  local installed="false"
  [ -f "${STATE_FILE}" ] && installed="true"
  if [ "${JSON_MODE}" = "1" ]; then
    printf '{"module":"discord-bot","installed":%s,"status":"planned","repo":"SimussRSG/dynastio-discord-bot"}\n' "${installed}"
  else
    log_info "Module 'discord-bot' — status: planned (repo: SimussRSG/dynastio-discord-bot)"
  fi
}

module_install() {
  die "Module 'discord-bot' is a reserved plugin slot. Create repo SimussRSG/dynastio-discord-bot and wire install here."
}

module_update() {
  die "Module 'discord-bot' is not installed yet."
}

module_remove() {
  require_root
  rm -f "${STATE_FILE}"
  log_ok "Module 'discord-bot' state removed."
}
