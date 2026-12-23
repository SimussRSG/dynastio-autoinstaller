#!/usr/bin/env bash
# Module: config, node-card, ssh-key & capabilities — frictionless GUI-over-SSH integration

cmd_capabilities() {
  local py
  py="$(_dynctl_python)" || die "python3 is required for capabilities."
  "${py}" - "${DYNCTL_VERSION}" "${DYNCTL_API_VERSION}" "${DYNCTL_HOME}" "${JSON_MODE}" <<'PY'
import json, pathlib, sys

ver, api_ver, home, json_mode = sys.argv[1], int(sys.argv[2]), pathlib.Path(sys.argv[3]), sys.argv[4] == "1"
reg_path = home / "modules" / "registry.json"
mod_ids = []
if reg_path.is_file():
    try:
        mod_ids = [m["id"] for m in json.loads(reg_path.read_text(encoding="utf-8")).get("modules", [])]
    except Exception:
        pass

data = {
    "ok": True,
    "dynctl_version": ver,
    "api_version": api_ver,
    "dynctl_path": "/usr/local/bin/dynctl",
    "commands": [
        "status",
        "verify",
        "capabilities",
        "node-card",
        "config show",
        "config set",
        "base install",
        "server install",
        "server start",
        "server stop",
        "server restart",
        "server logs",
        "server nginx",
        "server tls",
        "module list",
        "module status",
        "module install",
        "module update",
        "module remove",
        "ssh-key list",
        "ssh-key add",
        "ssh-key remove",
        "self-update",
    ],
    "modules": mod_ids,
}

if json_mode:
    print(json.dumps(data, ensure_ascii=False, indent=2))
else:
    print(f"dynctl v{ver} (API v{api_ver})")
    print("Commands:", ", ".join(data["commands"]))
    print("Modules :", ", ".join(data["modules"]))
PY
}

cmd_node_card() {
  local ip
  ip="$(detect_public_ipv4)"
  python3 - "${DYNCTL_VERSION}" "${DYNCTL_API_VERSION}" "${ip}" "${JSON_MODE}" <<'PY'
import json, pathlib, socket, sys

ver, api_ver, ip, json_mode = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4] == "1"
domain = ""
label = ""
srv_json = pathlib.Path("/root/dyn_private/settings/server.json")
if srv_json.is_file():
    try:
        s = json.loads(srv_json.read_text(encoding="utf-8")).get("server", {})
        domain = str(s.get("ssl_host") or "")
        label = str(s.get("label") or "")
        ip = str(s.get("ip") or ip)
    except Exception:
        pass

card = {
    "ok": True,
    "node_id": f"{socket.gethostname()}-{ip}".replace(".", "-"),
    "name": label or socket.gethostname(),
    "host": ip,
    "ssh_port": 22,
    "ssh_user": "root",
    "domain": domain,
    "dynctl_bin": "/usr/local/bin/dynctl",
    "dynctl_version": ver,
    "api_version": api_ver,
    "direct_url": f"https://dynast.io/?direct={domain}:443" if domain else "",
}

if json_mode:
    print(json.dumps(card, ensure_ascii=False, indent=2))
else:
    print("=== GUI Node Connection Card ===")
    print(json.dumps(card, ensure_ascii=False, indent=2))
    print("\nCopy this JSON into the GUI Control Center to connect this VPS.")
PY
}

cmd_config_show() {
  python3 - "${JSON_MODE}" <<'PY'
import json, pathlib, sys

json_mode = sys.argv[1] == "1"
srv_json = pathlib.Path("/root/dyn_private/settings/server.json")
env_file = pathlib.Path("/etc/dynastio/server-api.env")

cfg = {
    "ok": True,
    "domain": "",
    "public_ip": "",
    "label": "",
    "max_players": 50,
    "announcement_time": 15,
    "owner_uid": "",
    "has_pin_code": False,
    "has_web_password": False,
    "has_auth_secret": False,
}

if srv_json.is_file():
    try:
        s = json.loads(srv_json.read_text(encoding="utf-8")).get("server", {})
        cfg["domain"] = str(s.get("ssl_host") or "")
        cfg["public_ip"] = str(s.get("ip") or "")
        cfg["label"] = str(s.get("label") or "")
        cfg["max_players"] = int(s.get("connections_limit") or 50)
        cfg["announcement_time"] = int(s.get("announcement_time") or 15)
        cfg["owner_uid"] = str(s.get("uid") or "")
        cfg["has_pin_code"] = bool(s.get("pin_code"))
        cfg["has_web_password"] = bool(s.get("password"))
        cfg["has_auth_secret"] = bool(s.get("auth_secret"))
    except Exception as e:
        cfg["ok"] = False
        cfg["error"] = str(e)

cfg["api_env_exists"] = env_file.is_file()

if json_mode:
    print(json.dumps(cfg, ensure_ascii=False, indent=2))
else:
    for k, v in cfg.items():
        if k == "ok":
            continue
        print(f"  {k:20s}: {v}")
PY
}

cmd_config_set() {
  require_root
  local new_label=""
  local new_max=""
  local new_announce=""
  local new_domain=""
  local new_ip=""
  local apply=0

  while [ $# -gt 0 ]; do
    case "$1" in
      --label) new_label="${2:-}"; shift 2 ;;
      --max-players) new_max="${2:-}"; shift 2 ;;
      --announcement-time) new_announce="${2:-}"; shift 2 ;;
      --domain) new_domain="${2:-}"; shift 2 ;;
      --ip) new_ip="${2:-}"; shift 2 ;;
      --apply) apply=1; shift ;;
      *) die "Unknown config set flag: $1" ;;
    esac
  done

  [ -f "${DYNASTIO_DATA}/settings/server.json" ] || die "server.json not found at ${DYNASTIO_DATA}/settings/server.json"

  python3 - "${new_label}" "${new_max}" "${new_announce}" "${new_domain}" "${new_ip}" <<'PY'
import json, pathlib, sys

label, max_p, ann, domain, ip = sys.argv[1:6]
srv_path = pathlib.Path("/root/dyn_private/settings/server.json")
d = json.loads(srv_path.read_text(encoding="utf-8"))
srv = d.setdefault("server", {})
changed = {}

if label:
    srv["label"] = label
    changed["label"] = label
if max_p:
    srv["connections_limit"] = int(max_p)
    changed["max_players"] = int(max_p)
if ann:
    srv["announcement_time"] = int(ann)
    changed["announcement_time"] = int(ann)
if domain:
    srv["ssl_host"] = domain
    changed["domain"] = domain
if ip:
    srv["ip"] = ip
    changed["public_ip"] = ip

srv_path.write_text(json.dumps(d, ensure_ascii=False, indent=4) + "\n", encoding="utf-8")
PY

  if [ "${apply}" = "1" ]; then
    docker restart dynastio >/dev/null
  fi

  if [ "${JSON_MODE}" = "1" ]; then
    printf '{"ok":true,"applied":%s}\n' "$([ "${apply}" = "1" ] && echo true || echo false)"
  else
    log_ok "server.json updated (applied=${apply})"
  fi
}

cmd_config_action() {
  local sub="${1:-show}"
  shift || true
  case "${sub}" in
    show) cmd_config_show "$@" ;;
    set)  cmd_config_set "$@" ;;
    *)    die "Unknown config action: ${sub} (use: show|set)" ;;
  esac
}

cmd_ssh_key_action() {
  require_root
  local sub="${1:-list}"
  shift || true
  local auth_file="/root/.ssh/authorized_keys"
  mkdir -p /root/.ssh
  chmod 700 /root/.ssh
  touch "${auth_file}"
  chmod 600 "${auth_file}"

  case "${sub}" in
    list)
      python3 - "${auth_file}" "${JSON_MODE}" <<'PY'
import json, pathlib, sys
lines = [l.strip() for l in pathlib.Path(sys.argv[1]).read_text(encoding="utf-8").splitlines() if l.strip() and not l.strip().startswith("#")]
keys = []
for i, l in enumerate(lines, 1):
    parts = l.split()
    keys.append({
        "index": i,
        "type": parts[0] if len(parts) > 0 else "",
        "comment": parts[2] if len(parts) > 2 else "",
        "fingerprint_preview": (parts[1][:16] + "...") if len(parts) > 1 else "",
    })
if sys.argv[2] == "1":
    print(json.dumps({"ok": True, "count": len(keys), "keys": keys}, ensure_ascii=False, indent=2))
else:
    if not keys:
        print("No authorized SSH keys.")
    for k in keys:
        print(f"  {k['index']}. {k['type']} {k['fingerprint_preview']} {k['comment']}")
PY
      ;;
    add)
      local pubkey="${1:-}"
      [ -n "${pubkey}" ] || die "Provide SSH public key string: dynctl ssh-key add 'ssh-ed25519 AAAA... gui-center'"
      if ! grep -Fqx "${pubkey}" "${auth_file}"; then
        printf '%s\n' "${pubkey}" >> "${auth_file}"
      fi
      if [ "${JSON_MODE}" = "1" ]; then
        printf '{"ok":true,"action":"add"}\n'
      else
        log_ok "SSH public key added to ${auth_file}"
      fi
      ;;
    remove)
      local pattern="${1:-}"
      [ -n "${pattern}" ] || die "Provide key comment or substring to remove: dynctl ssh-key remove 'gui-center'"
      python3 - "${auth_file}" "${pattern}" "${JSON_MODE}" <<'PY'
import json, pathlib, sys
p = pathlib.Path(sys.argv[1])
pat = sys.argv[2]
lines = p.read_text(encoding="utf-8").splitlines()
kept = [l for l in lines if pat not in l]
removed = len(lines) - len(kept)
p.write_text(("\n".join(kept) + "\n") if kept else "", encoding="utf-8")
if sys.argv[3] == "1":
    print(json.dumps({"ok": True, "removed": removed}))
else:
    print(f"[OK] Removed {removed} key(s) matching '{pat}'")
PY
      ;;
    *)
      die "Unknown ssh-key action: ${sub} (use: list|add|remove)"
      ;;
  esac
}
