#!/usr/bin/env bash
# Self-healing bootstrapper for dynctl (Dynast.io Ecosystem Auto-Installer)
set -euo pipefail

REPO_URL="${DYNCTL_REPO_URL:-https://github.com/SimussRSG/dynastio-autoinstaller.git}"
INSTALL_DIR="${DYNCTL_INSTALL_DIR:-/opt/stacks/dynastio-autoinstaller}"
BIN_LINK="/usr/local/bin/dynctl"

if [ "$(id -u)" -ne 0 ]; then
  echo "[ERR] Run install.sh as root (sudo)." >&2
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive

heal_bootstrap_apt() {
  if ! pgrep -x 'apt|apt-get|dpkg|unattended-upgr' >/dev/null 2>&1; then
    rm -f /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock /var/lib/apt/lists/lock /var/cache/apt/archives/lock 2>/dev/null || true
  fi
  dpkg --configure -a >/dev/null 2>&1 || true
  apt-get -f install -y -qq >/dev/null 2>&1 || true
}

if ! command -v git >/dev/null 2>&1 || ! command -v curl >/dev/null 2>&1; then
  echo "[INFO] Installing bootstrap prerequisites (git, curl, ca-certificates)..."
  heal_bootstrap_apt
  apt-get update -qq || { rm -rf /var/lib/apt/lists/*; apt-get update -qq; }
  apt-get install -y -qq git ca-certificates curl || { heal_bootstrap_apt; apt-get update -qq && apt-get install -y -qq git ca-certificates curl; }
fi

mkdir -p "$(dirname "${INSTALL_DIR}")"

clone_fresh() {
  rm -rf "${INSTALL_DIR}"
  local attempt=1
  while [ "${attempt}" -le 3 ]; do
    if git clone --depth 1 "${REPO_URL}" "${INSTALL_DIR}"; then
      return 0
    fi
    echo "[WARN] git clone failed (attempt ${attempt}/3), retrying in $((attempt * 3))s..." >&2
    rm -rf "${INSTALL_DIR}"
    sleep $((attempt * 3))
    attempt=$((attempt + 1))
  done
  return 1
}

if [ -d "${INSTALL_DIR}/.git" ]; then
  echo "[INFO] Updating existing dynctl at ${INSTALL_DIR}..."
  if ! git -C "${INSTALL_DIR}" pull --ff-only; then
    echo "[WARN] Local repo diverged or dirty — resetting cleanly to origin/main..."
    if ! (git -C "${INSTALL_DIR}" fetch origin main && git -C "${INSTALL_DIR}" reset --hard origin/main); then
      echo "[WARN] git recovery failed — re-cloning fresh copy..."
      clone_fresh
    fi
  fi
else
  echo "[INFO] Cloning ${REPO_URL} -> ${INSTALL_DIR}..."
  clone_fresh
fi

chmod +x "${INSTALL_DIR}/bin/dynctl" "${INSTALL_DIR}/install.sh" "${INSTALL_DIR}"/lib/*.sh "${INSTALL_DIR}"/modules/*.sh
ln -sf "${INSTALL_DIR}/bin/dynctl" "${BIN_LINK}"

echo "[OK] dynctl installed at ${BIN_LINK}"
echo "Next steps:"
echo "  dynctl status"
echo "  dynctl verify"
echo "  dynctl heal all"
echo "  dynctl help"
