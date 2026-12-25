#!/usr/bin/env bash
# Module: mods-free — Curated Free Rhai Server Mods Pack

MODULE_ID="mods-free"
MODULE_REPO="SimussRSG/dynastio-mods-free"
MODULE_EDITION="free"

module_status() {
  cmd_module_status_generic "${MODULE_ID}" "${MODULE_REPO}" "${MODULE_EDITION}"
}

module_install() {
  local target_mod="${1:-all}"
  local prev_json="${JSON_MODE}"
  export JSON_MODE=0
  cmd_module_install_generic "${MODULE_ID}" "${MODULE_REPO}" "${MODULE_EDITION}" >/dev/null
  export JSON_MODE="${prev_json}"

  local py
  py="$(_dynctl_python)" || die "python3 is required to deploy free mods."
  local out
  out="$("${py}" "${STACKS_ROOT}/${MODULE_ID}/scripts/deploy-mod.py" install "${target_mod}")" || die "Failed to deploy free mod '${target_mod}'"
  if [ "${JSON_MODE}" = "1" ]; then
    printf '%s\n' "${out}"
  else
    log_ok "Free mod '${target_mod}' installed and enabled in server.json."
  fi
}

module_update() {
  module_install "$@"
}

module_remove() {
  local target_mod="${1:-all}"
  if [ -f "${STACKS_ROOT}/${MODULE_ID}/scripts/deploy-mod.py" ]; then
    local py
    py="$(_dynctl_python || true)"
    if [ -n "${py}" ]; then
      "${py}" "${STACKS_ROOT}/${MODULE_ID}/scripts/deploy-mod.py" remove "${target_mod}" >/dev/null || true
    fi
  fi
  if [ "${target_mod}" = "all" ]; then
    cmd_module_remove_generic "${MODULE_ID}"
  elif [ "${JSON_MODE}" = "1" ]; then
    printf '{"ok":true,"action":"remove","module":"%s","mod":"%s"}\n' "${MODULE_ID}" "${target_mod}"
  else
    log_ok "Free mod '${target_mod}' removed."
  fi
}
