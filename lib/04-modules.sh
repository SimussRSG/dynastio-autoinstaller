#!/usr/bin/env bash
# Module: plugin-slots — declarative registry & lifecycle hooks for ecosystem modules

ensure_nodejs() {
  if command -v node >/dev/null 2>&1; then
    local major
    major="$(node -v 2>/dev/null | sed -E 's/^v([0-9]+).*/\1/' || echo 0)"
    if [ "${major:-0}" -ge 20 ]; then
      return 0
    fi
  fi
  log_info "Installing Node.js 22 LTS runtime..."
  if command -v curl >/dev/null 2>&1 && command -v apt-get >/dev/null 2>&1; then
    if curl -fsSL https://deb.nodesource.com/setup_22.x | bash - >/dev/null 2>&1; then
      DEBIAN_FRONTEND=noninteractive apt-get install -y -qq nodejs >/dev/null 2>&1 && return 0
    fi
    DEBIAN_FRONTEND=noninteractive apt-get update -qq >/dev/null 2>&1 || true
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq nodejs npm >/dev/null 2>&1 && return 0
  fi
  command -v node >/dev/null 2>&1
}

setup_node_systemd_service() {
  local svc_name="$1"
  local description="$2"
  local work_dir="$3"
  local entry_script="$4"
  local env_file="$5"

  [ -d /etc/systemd/system ] || return 0
  local node_bin
  node_bin="$(command -v node || echo /usr/bin/node)"
  cat > "/etc/systemd/system/${svc_name}.service" <<EOF
[Unit]
Description=${description}
After=network-online.target docker.service
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=${work_dir}
EnvironmentFile=-${env_file}
ExecStart=${node_bin} ${work_dir}/${entry_script}
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload >/dev/null 2>&1 || true
  systemctl enable "${svc_name}.service" >/dev/null 2>&1 || true
  systemctl restart "${svc_name}.service" >/dev/null 2>&1 || true
}

cmd_module_list() {
  local py
  py="$(_dynctl_python)" || die "python3 is required to list modules."
  "${py}" - "${DYNCTL_HOME}/modules/registry.json" "${MODULES_STATE_DIR}" "${JSON_MODE}" <<'PY'
import json, pathlib, sys

reg = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
state_dir = pathlib.Path(sys.argv[2])
json_mode = sys.argv[3] == "1"
out = []
for m in reg.get("modules", []):
    installed = (state_dir / f"{m['id']}.installed").is_file()
    out.append({
        "id": m["id"],
        "name": m["name"],
        "edition": m.get("edition", "free"),
        "version": m.get("version", "0.3.0"),
        "repo": m.get("repo", ""),
        "description": m["description"],
        "dependencies": m.get("dependencies", []),
        "installed": installed,
        "status": "installed" if installed else m.get("status", "available"),
    })
if json_mode:
    print(json.dumps({"ok": True, "modules": out}, ensure_ascii=False, indent=2))
else:
    print(f"{'ID':18s} {'EDITION':8s} {'STATUS':10s} {'VERSION':8s} {'NAME':28s} DESCRIPTION")
    for m in out:
        print(f"{m['id']:18s} {m['edition']:8s} {m['status']:10s} {m['version']:8s} {m['name']:28s} {m['description']}")
PY
}

cmd_module_status_generic() {
  local mod_id="$1"
  local repo="$2"
  local edition="${3:-free}"
  local state_file="${MODULES_STATE_DIR}/${mod_id}.installed"
  local target_dir="${STACKS_ROOT}/${mod_id}"
  local installed="false"
  local status="available"
  local commit=""

  if [ -f "${state_file}" ]; then
    installed="true"
    status="installed"
  fi
  if [ -d "${target_dir}/.git" ]; then
    commit="$(git -C "${target_dir}" rev-parse --short HEAD 2>/dev/null || true)"
  fi

  if [ "${JSON_MODE}" = "1" ]; then
    local py
    py="$(_dynctl_python)" || die "python3 is required for JSON output."
    "${py}" - "${mod_id}" "${edition}" "${repo}" "${installed}" "${status}" "${target_dir}" "${commit}" <<'PY'
import json, sys
print(json.dumps({
    "ok": True,
    "module": sys.argv[1],
    "edition": sys.argv[2],
    "repo": sys.argv[3],
    "installed": sys.argv[4] == "true",
    "status": sys.argv[5],
    "path": sys.argv[6],
    "commit": sys.argv[7] or None,
}, ensure_ascii=False, indent=2))
PY
  else
    log_info "Module '${mod_id}' [${edition}] — status: ${status}, repo: ${repo}, path: ${target_dir}${commit:+, commit: ${commit}}"
  fi
}

cmd_module_install_generic() {
  local mod_id="$1"
  local repo="$2"
  local edition="${3:-free}"
  local feature="${4:-${mod_id}}"

  require_root

  if [ "${edition}" = "premium" ]; then
    verify_pro_license "${feature}"
  fi

  command -v git >/dev/null 2>&1 || die "git is required to install module '${mod_id}'."

  local target_dir="${STACKS_ROOT}/${mod_id}"
  local state_file="${MODULES_STATE_DIR}/${mod_id}.installed"
  local repo_url
  if [[ "${repo}" == http://* ]] || [[ "${repo}" == https://* ]] || [[ "${repo}" == file://* ]] || [[ "${repo}" == /* ]]; then
    repo_url="${repo}"
  else
    repo_url="${DYNCTL_GIT_BASE_URL:-https://github.com}/${repo}.git"
  fi

  local is_fresh=0
  [ ! -d "${target_dir}" ] && is_fresh=1

  _rollback_module_install() {
    local reason="$1"
    log_warn "Rolling back failed installation of '${mod_id}'..."
    if [ "${is_fresh}" = "1" ] && [ -d "${target_dir}" ]; then
      rm -rf "${target_dir}"
    fi
    rm -f "${state_file}"
    die "Failed to install module '${mod_id}': ${reason} (rolled back)"
  }

  mkdir -p "${STACKS_ROOT}" "${MODULES_STATE_DIR}" || _rollback_module_install "could not create directories"

  if [ -d "${target_dir}/.git" ]; then
    log_info "Updating module '${mod_id}' in ${target_dir}..."
    if [ "${JSON_MODE}" = "1" ]; then
      git -C "${target_dir}" pull --ff-only >/dev/null 2>&1 || _rollback_module_install "git pull failed"
    else
      git -C "${target_dir}" pull --ff-only || _rollback_module_install "git pull failed"
    fi
  else
    log_info "Cloning ${repo_url} -> ${target_dir}..."
    if [ "${JSON_MODE}" = "1" ]; then
      git clone --depth 1 "${repo_url}" "${target_dir}" >/dev/null 2>&1 || _rollback_module_install "git clone failed"
    else
      git clone --depth 1 "${repo_url}" "${target_dir}" || _rollback_module_install "git clone failed"
    fi
  fi

  if [ -f "${target_dir}/install.sh" ]; then
    log_info "Running ${target_dir}/install.sh..."
    if [ "${JSON_MODE}" = "1" ]; then
      bash "${target_dir}/install.sh" >/dev/null 2>&1 || _rollback_module_install "install.sh exited with non-zero status"
    else
      bash "${target_dir}/install.sh" || _rollback_module_install "install.sh exited with non-zero status"
    fi
  elif [ -f "${target_dir}/package.json" ]; then
    ensure_nodejs || _rollback_module_install "failed to install Node.js runtime"
    local has_deps="0"
    local py_check
    py_check="$(_dynctl_python || true)"
    if [ -n "${py_check}" ]; then
      has_deps="$("${py_check}" -c 'import json,sys; d=json.load(open(sys.argv[1],encoding="utf-8")).get("dependencies") or {}; print("1" if len(d)>0 else "0")' "${target_dir}/package.json" 2>/dev/null || echo "1")"
    else
      has_deps="1"
    fi
    if [ "${has_deps}" = "1" ]; then
      command -v npm >/dev/null 2>&1 || _rollback_module_install "npm is required to install Node.js dependencies"
      log_info "Installing Node.js dependencies in ${target_dir}..."
      if [ -f "${target_dir}/package-lock.json" ]; then
        if [ "${JSON_MODE}" = "1" ]; then
          (cd "${target_dir}" && npm ci --omit=dev) >/dev/null 2>&1 || _rollback_module_install "npm ci --omit=dev failed"
        else
          (cd "${target_dir}" && npm ci --omit=dev) || _rollback_module_install "npm ci --omit=dev failed"
        fi
      else
        if [ "${JSON_MODE}" = "1" ]; then
          (cd "${target_dir}" && npm install --omit=dev) >/dev/null 2>&1 || _rollback_module_install "npm install --omit=dev failed"
        else
          (cd "${target_dir}" && npm install --omit=dev) || _rollback_module_install "npm install --omit=dev failed"
        fi
      fi
    else
      log_info "Zero-dependency Node.js module '${mod_id}' — skipping npm install."
    fi
  fi

  local commit=""
  commit="$(git -C "${target_dir}" rev-parse --short HEAD 2>/dev/null || true)"
  printf 'installed_at=%s\nrepo=%s\nedition=%s\ncommit=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${repo}" "${edition}" "${commit}" > "${state_file}" || _rollback_module_install "failed to write state file"

  if [ "${JSON_MODE}" = "1" ]; then
    local py
    py="$(_dynctl_python)" || die "python3 is required for JSON output."
    "${py}" - "${mod_id}" "${edition}" "${repo}" "${target_dir}" "${commit}" <<'PY'
import json, sys
print(json.dumps({
    "ok": True,
    "action": "install",
    "module": sys.argv[1],
    "edition": sys.argv[2],
    "repo": sys.argv[3],
    "path": sys.argv[4],
    "commit": sys.argv[5] or None,
}, ensure_ascii=False))
PY
  else
    log_ok "Module '${mod_id}' installed at ${target_dir}"
  fi
}

cmd_module_update_generic() {
  local mod_id="$1"
  local repo="$2"
  local edition="${3:-free}"
  local feature="${4:-${mod_id}}"
  local target_dir="${STACKS_ROOT}/${mod_id}"

  require_root
  if [ "${edition}" = "premium" ]; then
    verify_pro_license "${feature}"
  fi
  [ -d "${target_dir}/.git" ] || die "Module '${mod_id}' is not installed in ${target_dir}. Run: dynctl module install ${mod_id}"

  cmd_module_install_generic "${mod_id}" "${repo}" "${edition}" "${feature}"
}

cmd_module_remove_generic() {
  local mod_id="$1"
  local target_dir="${STACKS_ROOT}/${mod_id}"
  local state_file="${MODULES_STATE_DIR}/${mod_id}.installed"

  require_root
  rm -rf "${target_dir}"
  rm -f "${state_file}"

  if [ "${JSON_MODE}" = "1" ]; then
    printf '{"ok":true,"action":"remove","module":"%s"}\n' "${mod_id}"
  else
    log_ok "Module '${mod_id}' removed."
  fi
}

cmd_module_action() {
  local action="${1:-list}"
  local mod_id="${2:-}"
  shift 2 2>/dev/null || true

  if [ "${action}" = "list" ]; then
    cmd_module_list
    return 0
  fi

  [ -n "${mod_id}" ] || die "Specify module id (run: dynctl module list)"
  local script="${DYNCTL_HOME}/modules/${mod_id}.sh"
  [ -f "${script}" ] || die "Unknown module '${mod_id}' (missing ${script})"

  # shellcheck disable=SC1090
  source "${script}"
  local fn="module_${action}"
  if ! declare -F "${fn}" >/dev/null 2>&1; then
    die "Module '${mod_id}' does not implement '${action}'"
  fi
  "${fn}" "$@"
}
