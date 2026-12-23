#!/usr/bin/env bash
# Module: badge-proxy — WebSocket Badge & Role Proxy on 127.0.0.1:8090 (requires active Pro license)

MODULE_ID="badge-proxy"
MODULE_REPO="SimussRSG/dynastio-badge-proxy"
MODULE_EDITION="premium"
MODULE_FEATURE="proxy.badge"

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
