#!/usr/bin/env bash
# Module: backup — Full hot backup of Dynast.io (SQLite, settings, maps, mods, resource-packs, all .env, nginx)

BACKUP_DIR="/var/backups/dynastio"
STATE_FILE="${MODULES_STATE_DIR}/backup.installed"

module_status() {
  local count=0
  local latest=""
  if [ -d "${BACKUP_DIR}" ]; then
    count="$(find "${BACKUP_DIR}" -maxdepth 1 -name 'dynastio-*.tar.gz' 2>/dev/null | wc -l | tr -d ' ')"
    latest="$(find "${BACKUP_DIR}" -maxdepth 1 -name 'dynastio-*.tar.gz' -printf '%T@ %p\n' 2>/dev/null | sort -nr | head -n1 | awk '{print $2}')"
  fi
  local installed="false"
  [ -f "${STATE_FILE}" ] && installed="true"
  if [ "${JSON_MODE}" = "1" ]; then
    local py
    py="$(_dynctl_python)" || die "python3 is required for JSON output."
    "${py}" - "${count}" "${latest}" "${BACKUP_DIR}" "${installed}" <<'PY'
import json, sys
print(json.dumps({
    "ok": True,
    "module": "backup",
    "installed": sys.argv[4] == "true",
    "status": "available",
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
  archive="${BACKUP_DIR}/dynastio-full-${ts}.tar.gz"

  mkdir -p "${tmp_dir}/dyn_private" "${tmp_dir}/etc_dynastio" "${tmp_dir}/etc_stacks" "${tmp_dir}/nginx"

  # Hot SQLite backup
  if [ -f "${DYNASTIO_DATA}/data.sqlite" ]; then
    if command -v sqlite3 >/dev/null 2>&1; then
      sqlite3 "${DYNASTIO_DATA}/data.sqlite" ".backup '${tmp_dir}/dyn_private/data.sqlite'"
    else
      cp -a "${DYNASTIO_DATA}/data.sqlite" "${tmp_dir}/dyn_private/data.sqlite"
    fi
  fi

  # Settings, maps, mods, resource-packs & root JSON configs
  for d in settings maps mods resource-packs; do
    [ -d "${DYNASTIO_DATA}/${d}" ] && cp -a "${DYNASTIO_DATA}/${d}" "${tmp_dir}/dyn_private/${d}"
  done
  for f in badges.json text_for_proxy.json; do
    [ -f "${DYNASTIO_DATA}/${f}" ] && cp -a "${DYNASTIO_DATA}/${f}" "${tmp_dir}/dyn_private/${f}"
  done

  # All .env configs & Nginx config
  [ -d /etc/dynastio ] && cp -a /etc/dynastio/. "${tmp_dir}/etc_dynastio/" 2>/dev/null || true
  [ -d /etc/stacks ] && cp -a /etc/stacks/. "${tmp_dir}/etc_stacks/" 2>/dev/null || true
  [ -f /etc/nginx/conf.d/dynastio.conf ] && cp -a /etc/nginx/conf.d/dynastio.conf "${tmp_dir}/nginx/dynastio.conf"

  tar -czf "${archive}" -C "${tmp_dir}" .
  rm -rf "${tmp_dir}"

  # Keep last 14 backups
  ls -1t "${BACKUP_DIR}"/dynastio-*.tar.gz 2>/dev/null | tail -n +15 | xargs -r rm -f
  date -Iseconds > "${STATE_FILE}"

  if [ "${JSON_MODE}" = "1" ]; then
    printf '{"ok":true,"module":"backup","archive":"%s"}\n' "${archive}"
  else
    log_ok "Full server backup saved: ${archive}"
  fi
}

module_update() {
  module_install "$@"
}

module_remove() {
  require_root
  rm -f "${STATE_FILE}"
  log_ok "Backup module state cleared (archives in ${BACKUP_DIR} preserved)"
}
