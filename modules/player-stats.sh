#!/usr/bin/env bash
# Module: player-stats — Online Player Collector, Leaderboard API & Webhooks (port 3101)

MODULE_ID="player-stats"
MODULE_REPO="SimussRSG/dynastio-player-stats"
MODULE_EDITION="free"

module_status() {
  cmd_module_status_generic "${MODULE_ID}" "${MODULE_REPO}" "${MODULE_EDITION}"
}

module_install() {
  cmd_module_install_generic "${MODULE_ID}" "${MODULE_REPO}" "${MODULE_EDITION}"
}

module_update() {
  cmd_module_update_generic "${MODULE_ID}" "${MODULE_REPO}" "${MODULE_EDITION}"
}

module_remove() {
  cmd_module_remove_generic "${MODULE_ID}"
}
