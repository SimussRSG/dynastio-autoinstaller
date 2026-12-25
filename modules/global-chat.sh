#!/usr/bin/env bash
# Module: global-chat — Dynast.io <-> Discord Global Chat Mod & Bridge

MODULE_ID="global-chat"
MODULE_REPO="SimussRSG/dynastio-mods-free"
MODULE_EDITION="free"

module_status() {
  local installed="false"
  local status="available"
  if [ -f "/root/dyn_private/mods/global-chat/mod.toml" ]; then
    installed="true"
    status="installed"
  fi
  if [ "${JSON_MODE}" = "1" ]; then
    printf '{"ok":true,"module":"%s","edition":"%s","installed":%s,"status":"%s"}\n' \
      "${MODULE_ID}" "${MODULE_EDITION}" "${installed}" "${status}"
  else
    log_info "Module '${MODULE_ID}' [${MODULE_EDITION}] — status: ${status}"
  fi
}

module_install() {
  require_root
  local prev_json="${JSON_MODE}"
  export JSON_MODE=0
  cmd_module_install_generic "mods-free" "${MODULE_REPO}" "${MODULE_EDITION}" >/dev/null
  export JSON_MODE="${prev_json}"

  local py
  py="$(_dynctl_python)" || die "python3 is required to deploy global-chat."
  local out
  out="$("${py}" "${STACKS_ROOT}/mods-free/scripts/deploy-mod.py" install global-chat)" || die "Failed to deploy global-chat"
  mkdir -p "${MODULES_STATE_DIR}"
  printf 'installed_at=%s\nrepo=%s\nedition=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${MODULE_REPO}" "${MODULE_EDITION}" > "${MODULES_STATE_DIR}/${MODULE_ID}.installed"
  if [ "${JSON_MODE}" = "1" ]; then
    printf '%s\n' "${out}"
  else
    log_ok "Global Chat mod and bridge installed and activated."
  fi
}

module_update() {
  module_install "$@"
}

module_remove() {
  require_root
  local py
  py="$(_dynctl_python)" || die "python3 is required to remove global-chat."
  if [ -f "${STACKS_ROOT}/mods-free/scripts/deploy-mod.py" ]; then
    "${py}" "${STACKS_ROOT}/mods-free/scripts/deploy-mod.py" remove global-chat >/dev/null || true
  fi
  rm -f "${MODULES_STATE_DIR}/${MODULE_ID}.installed"
  if [ "${JSON_MODE}" = "1" ]; then
    printf '{"ok":true,"action":"remove","module":"%s"}\n' "${MODULE_ID}"
  else
    log_ok "Global Chat mod removed."
  fi
}
