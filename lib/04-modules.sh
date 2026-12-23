#!/usr/bin/env bash
# Module: plugin-slots — declarative registry & lifecycle hooks for ecosystem modules

cmd_module_list() {
  python3 - "${DYNCTL_HOME}/modules/registry.json" "${JSON_MODE}" <<'PY'
import json, pathlib, sys
reg = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
json_mode = sys.argv[2] == "1"
out = []
for m in reg.get("modules", []):
    installed = pathlib.Path(f"/var/lib/stacks/modules/{m['id']}.installed").is_file()
    out.append({
        "id": m["id"],
        "name": m["name"],
        "description": m["description"],
        "repo": m.get("repo", ""),
        "status": "installed" if installed else m.get("status", "planned"),
    })
if json_mode:
    print(json.dumps({"modules": out}, ensure_ascii=False, indent=2))
else:
    print(f"{'ID':14s} {'STATUS':10s} {'NAME':26s} DESCRIPTION")
    for m in out:
        print(f"{m['id']:14s} {m['status']:10s} {m['name']:26s} {m['description']}")
PY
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
