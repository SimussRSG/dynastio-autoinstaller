#!/usr/bin/env bash
# Module: mods-pro — Premium Rhai Server Mods Pack (requires active Pro license)

MODULE_ID="mods-pro"
MODULE_REPO="SimussRSG/dynastio-mods-pro"
MODULE_EDITION="premium"
MODULE_FEATURE="mods.pro"

module_status() {
  cmd_module_status_generic "${MODULE_ID}" "${MODULE_REPO}" "${MODULE_EDITION}"
}

module_install() {
  verify_pro_license "${MODULE_FEATURE}"
  cmd_module_install_generic "${MODULE_ID}" "${MODULE_REPO}" "${MODULE_EDITION}" "${MODULE_FEATURE}"
}

module_update() {
  verify_pro_license "${MODULE_FEATURE}"
  cmd_module_update_generic "${MODULE_ID}" "${MODULE_REPO}" "${MODULE_EDITION}" "${MODULE_FEATURE}"
}

module_remove() {
  cmd_module_remove_generic "${MODULE_ID}"
}
