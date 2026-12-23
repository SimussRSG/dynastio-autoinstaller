#!/usr/bin/env bash
# Module: discord-bot-free — Discord Live Status Bot (Free Edition)

MODULE_ID="discord-bot-free"
MODULE_REPO="SimussRSG/dynastio-discord-bot-free"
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
