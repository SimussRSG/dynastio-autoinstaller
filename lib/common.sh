#!/usr/bin/env bash
# Shared helpers for dynctl (logging, JSON API envelope, config loading, root checks, license verification)

DYNCTL_VERSION="0.4.0"
DYNCTL_API_VERSION=1
STACKS_ROOT="${STACKS_ROOT:-/opt/stacks}"
STACKS_ETC="${STACKS_ETC:-/etc/stacks}"
STACKS_VAR="${STACKS_VAR:-/var/lib/stacks}"
DYNASTIO_ETC="${DYNASTIO_ETC:-/etc/dynastio}"
DYNASTIO_DATA="${DYNASTIO_DATA:-/root/dyn_private}"
MODULES_STATE_DIR="${MODULES_STATE_DIR:-${STACKS_VAR}/modules}"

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

_dynctl_python() {
  if command -v python3 >/dev/null 2>&1 && python3 -c "pass" >/dev/null 2>&1; then
    printf 'python3'
  elif command -v python >/dev/null 2>&1 && python -c "pass" >/dev/null 2>&1; then
    printf 'python'
  else
    return 1
  fi
}

json_escape() {
  local py
  py="$(_dynctl_python)" || { printf '"%s"' "$1"; return 0; }
  "${py}" -c 'import json, sys; print(json.dumps(sys.argv[1], ensure_ascii=False), end="")' "$1"
}

die() {
  local msg="$*"
  if [ "${JSON_MODE}" = "1" ]; then
    local py
    if py="$(_dynctl_python)"; then
      "${py}" - "${msg}" <<'PY'
import json, sys
print(json.dumps({"ok": False, "error": sys.argv[1]}, ensure_ascii=False))
PY
    else
      printf '{"ok":false,"error":"%s"}\n' "${msg//\"/\\\"}"
    fi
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
  [ -n "${env_file}" ] && [ -f "${env_file}" ] || return 0
  # Parse via Python so unquoted values with spaces (e.g. "Simuss Server") never execute as commands
  # and never trigger bash injection. Fall back to shell source only if python is missing.
  local py
  if py="$(_dynctl_python)"; then
    local exports=""
    exports="$("${py}" - "${env_file}" <<'PY'
import pathlib, shlex, sys
for line in pathlib.Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace").splitlines():
    s = line.strip()
    if not s or s.startswith("#") or "=" not in line:
        continue
    k, v = line.split("=", 1)
    key = k.strip()
    if key.startswith("export "):
        key = key[7:].strip()
    if not key or not (key[0].isalpha() or key[0] == "_") or not key.replace("_", "").isalnum():
        continue
    val = v.strip()
    if len(val) >= 2 and val[0] == val[-1] and val[0] in ("'", '"'):
        val = val[1:-1]
    print(f"export {key}={shlex.quote(val)}")
PY
    )"
    [ -n "${exports}" ] && eval "${exports}"
  else
    set -a
    # shellcheck disable=SC1090
    source "${env_file}"
    set +a
  fi
}

verify_pro_license() {
  local feature="${1:-premium}"
  local lic_env="${DYNASTIO_LICENSE_ENV:-${DYNASTIO_ETC}/license.env}"
  local orig_url="${LICENSE_API_URL:-}"
  local orig_key="${LICENSE_KEY:-}"

  if [ -f "${lic_env}" ]; then
    load_env_file "${lic_env}"
  fi
  [ -n "${orig_url}" ] && LICENSE_API_URL="${orig_url}"
  [ -n "${orig_key}" ] && LICENSE_KEY="${orig_key}"

  if [ -z "${LICENSE_API_URL:-}" ] || [ -z "${LICENSE_KEY:-}" ]; then
    die "Premium feature '${feature}' requires LICENSE_API_URL and LICENSE_KEY (configure ${lic_env} or set environment variables)."
  fi

  local py
  py="$(_dynctl_python)" || die "python3 is required to verify pro license."

  local err_msg=""
  if ! err_msg="$("${py}" - "${LICENSE_API_URL}" "${LICENSE_KEY}" "${feature}" "${DYNCTL_VERSION}" <<'PY'
import json, sys, urllib.error, urllib.request

base_url = sys.argv[1].rstrip("/")
key = sys.argv[2]
feature = sys.argv[3]
version = sys.argv[4]
url = f"{base_url}/api/v1/licenses/verify"
payload = json.dumps({"key": key, "feature": feature}).encode("utf-8")
req = urllib.request.Request(
    url,
    data=payload,
    headers={
        "Content-Type": "application/json",
        "User-Agent": f"dynctl/{version}",
    },
    method="POST",
)

try:
    with urllib.request.urlopen(req, timeout=5) as resp:
        raw = resp.read().decode("utf-8")
        data = json.loads(raw) if raw else {}
except urllib.error.HTTPError as e:
    try:
        err_data = json.loads(e.read().decode("utf-8"))
        reason = err_data.get("error") or err_data.get("reason") or f"HTTP {e.code}"
    except Exception:
        reason = f"HTTP {e.code}"
    print(f"License verification failed: {reason}")
    sys.exit(1)
except Exception as e:
    print(f"License API unreachable ({url}): {e}")
    sys.exit(1)

status = str(data.get("status") or "").lower()
valid_flag = data.get("valid")
ok_flag = data.get("ok")
is_valid = (valid_flag is True) or (valid_flag is None and ok_flag is True)

if not is_valid or status in ("revoked", "expired", "invalid", "suspended"):
    reason = data.get("reason") or data.get("error") or status or "invalid license"
    print(f"License rejected for '{feature}': {reason}")
    sys.exit(1)

sys.exit(0)
PY
  )"; then
    die "${err_msg:-License verification failed for feature '${feature}'.}"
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
  local py
  py="$(_dynctl_python)" || die "python3 is required to render templates."
  "${py}" - "${tmpl}" "${dest}" "$@" <<'PY'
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
