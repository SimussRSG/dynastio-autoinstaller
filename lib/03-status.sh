#!/usr/bin/env bash
# Module: status & verify — human and machine-readable (--json) diagnostics for GUI/CLI

cmd_status() {
  local py
  py="$(_dynctl_python)" || die "python3 is required for status."
  "${py}" - "${DYNCTL_HOME}" "${JSON_MODE}" "${DYNCTL_VERSION}" "${DYNCTL_API_VERSION}" "${MODULES_STATE_DIR}" <<'PY'
import json, os, pathlib, shutil, socket, subprocess, sys, urllib.error, urllib.request

home = pathlib.Path(sys.argv[1])
json_mode = sys.argv[2] == "1"
dynctl_version = sys.argv[3]
api_version = int(sys.argv[4])
state_dir = pathlib.Path(sys.argv[5])

def run(cmd):
    try:
        p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=6)
        return p.returncode, p.stdout.strip()
    except Exception:
        return 1, ""

def svc_active(name):
    rc, out = run(["systemctl", "is-active", name])
    return out == "active"

def http_code(url):
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "dynctl/0.1"})
        with urllib.request.urlopen(req, timeout=5) as r:
            return r.status
    except urllib.error.HTTPError as e:
        return e.code
    except Exception:
        return 0

# System info
_, tz = run(["timedatectl", "show", "-p", "Timezone", "--value"])
_, swap_raw = run(["bash", "-c", "swapon --show --bytes --noheadings | awk '{s+=$3} END{print s+0}'"])
_, mem_raw = run(["bash", "-c", "free -b | awk '/^Mem:/ {print $2, $3, $7}'"])
mem_parts = [int(x) for x in mem_raw.split()] if mem_raw else [0, 0, 0]
disk = shutil.disk_usage("/")
load1, load5, load15 = os.getloadavg()

# Server config
domain = ""
label = ""
public_ip = ""
local_port = 8080
env_api = pathlib.Path("/etc/dynastio/server-api.env")
if env_api.is_file():
    try:
        for line in env_api.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.startswith("DYNASTIO_LOCAL_PORT="):
                val = line.split("=", 1)[1].strip().strip("'\"")
                if val.isdigit():
                    local_port = int(val)
            elif line.startswith("DYNASTIO_API_URL="):
                val = line.split("=", 1)[1].strip().strip("'\"").rstrip("/")
                if ":" in val:
                    tail = val.rsplit(":", 1)[-1]
                    if tail.isdigit():
                        local_port = int(tail)
    except Exception:
        pass
srv_json = pathlib.Path("/root/dyn_private/settings/server.json")
if srv_json.is_file():
    try:
        s = json.loads(srv_json.read_text(encoding="utf-8")).get("server", {})
        domain = str(s.get("ssl_host") or "")
        label = str(s.get("label") or "")
        public_ip = str(s.get("ip") or "")
    except Exception:
        pass

# Docker container
rc_d, d_out = run(["docker", "inspect", "-f", "{{.State.Running}}|{{.State.Status}}|{{.Config.Image}}", "dynastio"])
if rc_d == 0 and "|" in d_out:
    d_running, d_status, d_image = d_out.split("|", 2)
    d_running = d_running == "true"
else:
    d_running, d_status, d_image = False, "missing", ""

# TLS expiry
tls_valid = False
tls_not_after = ""
cert_path = pathlib.Path(f"/etc/letsencrypt/live/{domain}/fullchain.pem") if domain else None
if cert_path and cert_path.is_file():
    rc_c, out_c = run(["openssl", "x509", "-enddate", "-noout", "-in", str(cert_path)])
    if rc_c == 0 and "=" in out_c:
        tls_valid = True
        tls_not_after = out_c.split("=", 1)[1].strip()

# Endpoints
local_http = http_code(f"http://127.0.0.1:{local_port}/")
https_root = http_code(f"https://{domain}/") if domain else 0
https_cmd = http_code(f"https://{domain}/cmd") if domain else 0
https_mods = http_code(f"https://{domain}/mods") if domain else 0

# Announcement check
in_announce = False
announce_players = None
announce_limit = None
if label or domain:
    for url in (
        "https://announcement-silicon-valley-0-alpaca.dynast.cloud/all",
        "https://announcement-amsterdam-0-alpaca.dynast.cloud/all",
    ):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "dynctl/0.1"})
            data = json.loads(urllib.request.urlopen(req, timeout=6).read().decode("utf-8"))
            lst = data if isinstance(data, list) else data.get("servers", [])
            for item in lst:
                lbl = str(item.get("label") or "")
                if (label and label.lower() in lbl.lower()) or (domain and domain.lower() in json.dumps(item).lower()):
                    in_announce = True
                    announce_players = item.get("client_count")
                    announce_limit = item.get("connections_limit")
                    break
        except Exception:
            pass
        if in_announce:
            break

# Modules registry
reg_path = home / "modules" / "registry.json"
modules = []
if reg_path.is_file():
    try:
        reg = json.loads(reg_path.read_text(encoding="utf-8"))
        for m in reg.get("modules", []):
            state_file = state_dir / f"{m['id']}.installed"
            modules.append({
                "id": m["id"],
                "name": m["name"],
                "edition": m.get("edition", "free"),
                "status": "installed" if state_file.is_file() else m.get("status", "available"),
                "repo": m.get("repo", ""),
            })
    except Exception:
        pass

_, ufw_out = run(["bash", "-c", "ufw status | head -n 1"])
ufw_active = "active" in ufw_out.lower()

result = {
    "ok": True,
    "dynctl_version": dynctl_version,
    "api_version": api_version,
    "hostname": socket.gethostname(),
    "system": {
        "timezone": tz,
        "cpu_count": os.cpu_count() or 1,
        "load_avg": [round(load1, 2), round(load5, 2), round(load15, 2)],
        "mem_total_mb": mem_parts[0] // (1024 * 1024),
        "mem_avail_mb": mem_parts[2] // (1024 * 1024),
        "swap_mb": int(swap_raw or 0) // (1024 * 1024),
        "disk_free_gb": round(disk.free / (1024 ** 3), 2),
        "disk_total_gb": round(disk.total / (1024 ** 3), 2),
    },
    "services": {
        "docker": svc_active("docker"),
        "nginx": svc_active("nginx"),
        "fail2ban": svc_active("fail2ban"),
        "ufw": ufw_active,
    },
    "server": {
        "running": d_running,
        "status": d_status,
        "image": d_image,
        "domain": domain,
        "public_ip": public_ip,
        "label": label,
        "tls_valid": tls_valid,
        "tls_expires": tls_not_after,
        "local_http": local_http,
        "https_root": https_root,
        "https_cmd": https_cmd,
        "https_mods": https_mods,
        "in_announce": in_announce,
        "announce_players": announce_players,
        "announce_limit": announce_limit,
    },
    "modules": modules,
}

if json_mode:
    print(json.dumps(result, ensure_ascii=False, indent=2))
else:
    s = result["system"]
    sv = result["services"]
    sr = result["server"]
    print(f"=== dynctl v{result['dynctl_version']} ({result['hostname']}) ===")
    print(f"System  : CPU={s['cpu_count']} load={s['load_avg']} RAM={s['mem_avail_mb']}/{s['mem_total_mb']}MB Swap={s['swap_mb']}MB Disk={s['disk_free_gb']}/{s['disk_total_gb']}GB TZ={s['timezone']}")
    print(f"Services: docker={sv['docker']} nginx={sv['nginx']} fail2ban={sv['fail2ban']} ufw={sv['ufw']}")
    print(f"Dynast  : running={sr['running']} label={sr['label']} domain={sr['domain']} ip={sr['public_ip']}")
    print(f"HTTP/TLS: tls={sr['tls_valid']} (exp: {sr['tls_expires']}) local={sr['local_http']} https={sr['https_root']} /cmd={sr['https_cmd']} /mods={sr['https_mods']}")
    print(f"Announce: listed={sr['in_announce']} players={sr['announce_players']}/{sr['announce_limit']}")
    print("Modules :", ", ".join(f"{m['id']}[{m['status']}]" for m in result["modules"]))
PY
}

cmd_verify() {
  python3 - "${DYNCTL_HOME}" "${JSON_MODE}" <<'PY'
import json, os, subprocess, sys

home = sys.argv[1]
json_mode = sys.argv[2] == "1"
env = dict(os.environ)
env["JSON_MODE"] = "1"
env["DYNCTL_HOME"] = home
p = subprocess.run(
    ["bash", "-c", f'source "{home}/lib/common.sh"; source "{home}/lib/03-status.sh"; cmd_status'],
    stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=20, env=env,
)
if p.returncode != 0:
    print(p.stderr, file=sys.stderr)
    sys.exit(1)

st = json.loads(p.stdout)
checks = [
    ("swap_enabled", st["system"]["swap_mb"] >= 1500, f"{st['system']['swap_mb']}MB"),
    ("docker_active", st["services"]["docker"], str(st["services"]["docker"])),
    ("nginx_active", st["services"]["nginx"], str(st["services"]["nginx"])),
    ("fail2ban_active", st["services"]["fail2ban"], str(st["services"]["fail2ban"])),
    ("ufw_active", st["services"]["ufw"], str(st["services"]["ufw"])),
    ("dynastio_running", st["server"]["running"], st["server"]["status"]),
    ("tls_valid", st["server"]["tls_valid"], st["server"]["tls_expires"] or "missing"),
    ("local_http_200", st["server"]["local_http"] == 200, str(st["server"]["local_http"])),
    ("https_root_200", st["server"]["https_root"] == 200, str(st["server"]["https_root"])),
    ("cmd_blocked_403", st["server"]["https_cmd"] == 403, str(st["server"]["https_cmd"])),
    ("mods_blocked_403", st["server"]["https_mods"] == 403, str(st["server"]["https_mods"])),
    ("in_announcement", st["server"]["in_announce"], f"{st['server']['announce_players']}/{st['server']['announce_limit']}"),
]
all_ok = all(ok for _, ok, _ in checks)

if json_mode:
    print(json.dumps({
        "ok": all_ok,
        "passed": sum(1 for _, ok, _ in checks if ok),
        "total": len(checks),
        "checks": [{"name": n, "ok": ok, "detail": d} for n, ok, d in checks],
    }, ensure_ascii=False, indent=2))
else:
    for name, ok, detail in checks:
        mark = "PASS" if ok else "FAIL"
        print(f"  [{mark}] {name:18s} -> {detail}")
    print(f"Result: {'ALL OK' if all_ok else 'FAILED'} ({sum(1 for _, ok, _ in checks if ok)}/{len(checks)})")

sys.exit(0 if all_ok else 1)
PY
}
