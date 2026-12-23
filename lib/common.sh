#!/usr/bin/env bash
# Shared helpers for dynctl (logging, JSON API envelope, config loading, root checks)

DYNCTL_VERSION="0.2.0"
DYNCTL_API_VERSION=1
STACKS_ROOT="/opt/stacks"
STACKS_ETC="/etc/stacks"
STACKS_VAR="/var/lib/stacks"
DYNASTIO_ETC="/etc/dynastio"
DYNASTIO_DATA="/root/dyn_private"
MODULES_STATE_DIR="${STACKS_VAR}/modules"

JSON_MODE="${JSON_MODE:-0}"
NON_INTERACTIVE="${NON_INTERACTIVE:-0}"

log_info() {
  if [ "${JSON_MODE}" = "1" ]; then
    printf '[INFO] %s\n' "$*" >&2
  else
    printf '\033[1;34m[INFO]\033[0m %s\n' "$*"
  fi
}

log_ok() {
  if [ "${JSON_MODE}" = "1" ]; then
    printf '[OK] %s\n' "$*" >&2
  else
    printf '\033[1;32m[OK]\033[0m %s\n' "$*"
  fi
}

log_warn() {
  if [ "${JSON_MODE}" = "1" ]; then
    printf '[WARN] %s\n' "$*" >&2
  else
    printf '\033[1;33m[WARN]\033[0m %s\n' "$*"
  fi
}

log_err() {
  if [ "${JSON_MODE}" = "1" ]; then
    printf '[ERR] %s\n' "$*" >&2
  else
    printf '\033[1;31m[ERR]\033[0m %s\n' "$*" >&2
  fi
}

json_escape() {
  python3 -c 'import json, sys; print(json.dumps(sys.argv[1], ensure_ascii=False), end="")' "$1"
}

die() {
  local msg="$*"
  if [ "${JSON_MODE}" = "1" ]; then
    python3 - "${msg}" <<'PY'
import json, sys
print(json.dumps({"ok": False, "error": sys.argv[1]}, ensure_ascii=False))
PY
  else
    log_err "${msg}"
  fi
  exit 1
}

require_root() {
  if [ "$(id -u)" -ne 0 ]; then
    die "This command must be run as root (use sudo)."
  fi
}

load_env_file() {
  local env_file="$1"
  if [ -n "${env_file}" ] && [ -f "${env_file}" ]; then
    set -a
    # shellcheck disable=SC1090
    source "${env_file}"
    set +a
  fi
}

detect_public_ipv4() {
  local ip=""
  ip="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") {print $(i+1); exit}}')"
  if [ -z "${ip}" ]; then
    ip="$(curl -4 -fsS --max-time 5 https://api.ipify.org 2>/dev/null || true)"
  fi
  printf '%s' "${ip}"
}

render_template() {
  local tmpl="$1"
  local dest="$2"
  shift 2
  python3 - "${tmpl}" "${dest}" "$@" <<'PY'
import pathlib, sys
tmpl = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
dest = pathlib.Path(sys.argv[2])
for pair in sys.argv[3:]:
    k, v = pair.split("=", 1)
    tmpl = tmpl.replace("{{" + k + "}}", v)
dest.parent.mkdir(parents=True, exist_ok=True)
dest.write_text(tmpl, encoding="utf-8")
PY
}
