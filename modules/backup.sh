#!/usr/bin/env bash
# Module: backup — Safe SQLite hot backup + settings archive for Dynast.io

BACKUP_DIR="${BACKUP_DIR:-/var/backups/dynastio}"
STATE_FILE="${MODULES_STATE_DIR}/backup.installed"

module_status() {
  local count=0
  local latest=""
  local installed="false"
  [ -f "${STATE_FILE}" ] && installed="true"
  if [ -d "${BACKUP_DIR}" ]; then
    count="$(find "${BACKUP_DIR}" -maxdepth 1 -name 'dynastio-*.tar.gz' 2>/dev/null | wc -l | tr -d ' ')"
    latest="$(find "${BACKUP_DIR}" -maxdepth 1 -name 'dynastio-*.tar.gz' -printf '%T@ %p\n' 2>/dev/null | sort -nr | head -n1 | awk '{print $2}' || true)"
  fi
  if [ "${JSON_MODE}" = "1" ]; then
    local py
    py="$(_dynctl_python)" || die "python3 is required for JSON output."
    "${py}" - "${count}" "${latest}" "${BACKUP_DIR}" "${installed}" <<'PY'
import json, sys
print(json.dumps({
    "ok": True,
    "module": "backup",
    "edition": "free",
    "installed": sys.argv[4] == "true",
    "status": "installed" if sys.argv[4] == "true" else "available",
    "backup_dir": sys.argv[3],
    "backup_count": int(sys.argv[1]),
    "latest": sys.argv[2] or None,
}, ensure_ascii=False, indent=2))
PY
  else
    log_info "Backup dir: ${BACKUP_DIR} (archives: ${count}, latest: ${latest:-none})"
  fi
}

module_install() {
  require_root
  mkdir -p "${BACKUP_DIR}" "${MODULES_STATE_DIR}"
  local ts tmp_dir archive
  ts="$(date +%Y%m%d-%H%M%S)"
  tmp_dir="$(mktemp -d)"
  archive="${BACKUP_DIR}/dynastio-${ts}.tar.gz"

  if [ -f "${DYNASTIO_DATA}/data.sqlite" ]; then
    if command -v sqlite3 >/dev/null 2>&1; then
      sqlite3 "${DYNASTIO_DATA}/data.sqlite" ".backup '${tmp_dir}/data.sqlite'"
    else
      cp "${DYNASTIO_DATA}/data.sqlite" "${tmp_dir}/data.sqlite"
    fi
  fi
  [ -d "${DYNASTIO_DATA}/settings" ] && cp -r "${DYNASTIO_DATA}/settings" "${tmp_dir}/settings"

  tar -czf "${archive}" -C "${tmp_dir}" .
  rm -rf "${tmp_dir}"

  # Keep last 14 backups
  # shellcheck disable=SC2012
  ls -1t "${BACKUP_DIR}"/dynastio-*.tar.gz 2>/dev/null | tail -n +15 | xargs -r rm -f
  date -Iseconds > "${STATE_FILE}"

  if [ "${JSON_MODE}" = "1" ]; then
    printf '{"ok":true,"action":"install","module":"backup","archive":"%s"}\n' "${archive}"
  else
    log_ok "Backup saved: ${archive}"
  fi
}

module_update() {
  module_install "$@"
}

module_remove() {
  require_root
  rm -f "${STATE_FILE}"
  if [ "${JSON_MODE}" = "1" ]; then
    printf '{"ok":true,"action":"remove","module":"backup"}\n'
  else
    log_ok "Backup module state cleared (archives in ${BACKUP_DIR} preserved)"
  fi
}
