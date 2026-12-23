#!/usr/bin/env bash
# Module slot: mods (Rhai Mods & Resource-Packs Manager)

STATE_FILE="${MODULES_STATE_DIR}/mods.installed"

module_status() {
  local installed="false"
  [ -f "${STATE_FILE}" ] && installed="true"
  if [ "${JSON_MODE}" = "1" ]; then
    printf '{"module":"mods","installed":%s,"status":"planned","repo":"SimussRSG/dynastio-mods"}\n' "${installed}"
  else
    log_info "Module 'mods' — status: planned (repo: SimussRSG/dynastio-mods)"
  fi
}

module_install() {
  die "Module 'mods' is a reserved plugin slot. Create repo SimussRSG/dynastio-mods and wire install here."
}

module_update() {
  die "Module 'mods' is not installed yet."
}

module_remove() {
  require_root
  rm -f "${STATE_FILE}"
  log_ok "Module 'mods' state removed."
}
