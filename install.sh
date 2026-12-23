#!/usr/bin/env bash
# Bootstrapper for dynctl (Dynast.io Ecosystem Auto-Installer)
set -euo pipefail

REPO_URL="${DYNCTL_REPO_URL:-https://github.com/SimussRSG/dynastio-autoinstaller.git}"
INSTALL_DIR="${DYNCTL_INSTALL_DIR:-/opt/stacks/dynastio-autoinstaller}"
BIN_LINK="/usr/local/bin/dynctl"

if [ "$(id -u)" -ne 0 ]; then
  echo "[ERR] Run install.sh as root (sudo)." >&2
  exit 1
fi

if ! command -v git >/dev/null 2>&1; then
  apt-get update -qq && apt-get install -y -qq git ca-certificates curl
fi

mkdir -p "$(dirname "${INSTALL_DIR}")"

if [ -d "${INSTALL_DIR}/.git" ]; then
  echo "[INFO] Updating existing dynctl at ${INSTALL_DIR}..."
  git -C "${INSTALL_DIR}" pull --ff-only
else
  echo "[INFO] Cloning ${REPO_URL} -> ${INSTALL_DIR}..."
  git clone "${REPO_URL}" "${INSTALL_DIR}"
fi

chmod +x "${INSTALL_DIR}/bin/dynctl" "${INSTALL_DIR}/install.sh" "${INSTALL_DIR}"/lib/*.sh "${INSTALL_DIR}"/modules/*.sh
ln -sf "${INSTALL_DIR}/bin/dynctl" "${BIN_LINK}"

echo "[OK] dynctl installed at ${BIN_LINK}"
echo "Next steps:"
echo "  dynctl status"
echo "  dynctl verify"
echo "  dynctl help"
