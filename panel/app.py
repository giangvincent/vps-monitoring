#!/usr/bin/env python3
"""VPS Monitor Panel — Python 3 stdlib only, runs as root on the VPS.

Auth: token (printed once at install) -> session cookie (24h),
5 failed logins -> 10 minute lockout per IP.
Actions (install / add_site / deploy / restart / ufw / cicd) run as
subprocesses of /opt/vps-site-setup/vps-site-setup.sh and stream NDJSON
lines to the browser over SSE.
"""

import collections
import hashlib
import hmac
import http.client
import json
import os
import re
import shutil
import socket
import ssl
import subprocess
import threading
import time
import traceback
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib import request as urlreq
from urllib.parse import urlparse, parse_qs

BASE = Path(__file__).resolve().parent
STATIC = BASE / "static"
SETUP = os.environ.get("PANEL_SETUP_SCRIPT", "/opt/vps-site-setup/vps-site-setup.sh")
TOKEN_FILE = Path(os.environ.get("PANEL_TOKEN_FILE", "/etc/vps-panel/token"))
GH_TOKEN_FILE = Path("/etc/vps-panel/github.token")
META_DIR = Path("/var/lib/vps-site-setup/sites")
EVENTS_FILE = Path("/var/lib/vps-panel/events.jsonl")
NGX_ENABLED = Path("/etc/nginx/sites-enabled")
LOG_DIR = Path("/var/log/nginx")
PORT = int(os.environ.get("PANEL_PORT", "9001"))

SESSION_TTL = 86400
LOCK_COUNT, LOCK_SECS = 5, 600
EVENTS_MAX = 200
PROBE_INTERVAL = 60

sessions = {}          # sid -> expiry
login_fails = {}       # ip -> [count, locked_until]
actions = {}           # aid -> (queue, condition, state dict)
probes = {}            # domain -> probe result
probes_lock = threading.Lock()
sizes = {}             # dir -> (ts, bytes)
detect_cache = {"t": 0.0, "data": None}
public_ip_cache = {"t": 0.0, "ip": ""}
gh_cache = {}          # path -> (ts, data)
_cpu_prev = None

MIME = {".html": "text/html", ".js": "text/javascript", ".css": "text/css",
        ".svg": "image/svg+xml", ".png": "image/png", ".ico": "image/x-icon"}

RE_SERVER_NAME = re.compile(r"server_name\s+([^;]+);")
RE_ROOT = re.compile(r"root\s+([^;]+);")
RE_PROXY = re.compile(r"proxy_pass\s+(\S+);")


# ---------------------------------------------------------------- events
def append_event(kind, domain, message):
    rec = {"ts": round(time.time(), 3), "kind": kind, "domain": domain, "message": message}
    try:
        EVENTS_FILE.parent.mkdir(parents=True, exist_ok=True)
        with EVENTS_FILE.open("a") as f:
            f.write(json.dumps(rec) + "\n")
        lines = EVENTS_FILE.read_text().splitlines()
        if len(lines) > EVENTS_MAX:
            EVENTS_FILE.write_text("\n".join(lines[-EVENTS_MAX:]) + "\n")
    except OSError:
        pass


def read_events(limit=EVENTS_MAX):
    try:
        lines = EVENTS_FILE.read_text().splitlines()[-limit:]
        return [json.loads(l) for l in reversed(lines)]
    except (OSError, ValueError):
        return []


# ---------------------------------------------------------------- metadata
def read_meta(domain):
    out = {}
    try:
        for line in (META_DIR / f"{domain}.meta").read_text().splitlines():
            if "=" not in line:
                continue
            k, v = line.split("=", 1)
            v = v.strip()
            if v.startswith("$'") and v.endswith("'"):
                v = v[2:-1].encode().decode("unicode_escape", "replace")
            out[k] = v
    except OSError:
        pass
    return out


# ---------------------------------------------------------------- sites
def list_sites():
    sites = []
    if not NGX_ENABLED.is_dir():
        return sites
    for link in sorted(NGX_ENABLED.iterdir()):
        name = link.name
        if name.startswith("default"):
            continue
        try:
            conf = link.read_text(errors="replace")
        except OSError:
            continue
        m = RE_SERVER_NAME.search(conf)
        domain = m.group(1).split()[0] if m else name
        mr = RE_ROOT.search(conf)
        mp = RE_PROXY.search(conf)
        meta = read_meta(domain)
        managed = bool(meta.get("TYPE"))
        site = {
            "domain": domain,
            "managed": managed,
            "type": meta.get("TYPE", ""),
            "root": mr.group(1).strip() if mr else "",
            "proxy": mp.group(1).strip() if mp else "",
            "service": meta.get("SERVICE_NAME", ""),
            "github_repo": meta.get("GITHUB_REPO", ""),
            "db": None,
            "size": dir_size(meta.get("SITE_DIR") or meta.get("APP_DIR") or ""),
        }
        if managed and meta.get("DB_ENGINE") not in (None, "", "none"):
            site["db"] = {"engine": meta["DB_ENGINE"], "name": meta.get("DB_NAME", ""),
                          "user": meta.get("DB_USER", "")}
        with probes_lock:
            site["probe"] = probes.get(domain)
        sites.append(site)
    return sites


def dir_size(path):
    if not path or not Path(path).is_dir():
        return None
    now = time.time()
    hit = sizes.get(path)
    if hit and now - hit[0] < 300:
        return hit[1]
    try:
        out = subprocess.run(["du", "-sb", path], capture_output=True, text=True, timeout=30)
        total = int(out.stdout.split()[0]) if out.returncode == 0 else None
    except (OSError, ValueError, IndexError):
        total = None
    if total is not None:
        sizes[path] = (now, total)
    return total


# ---------------------------------------------------------------- probes
def state_of(code):
    if code == 0:
        return "dead"
    if 200 <= code < 400:
        return "live"
    if code in (401, 403):
        return "up"
    return "error"


def local_ip():
    now = time.time()
    if now - public_ip_cache["t"] < 300:
        return public_ip_cache["ip"]
    ip = ""
    try:
        ip = urlreq.urlopen("https://api.ipify.org", timeout=4).read().decode().strip()
    except Exception:
        try:
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            s.connect(("8.8.8.8", 80))
            ip = s.getsockname()[0]
            s.close()
        except OSError:
            pass
    public_ip_cache.update(t=now, ip=ip)
    return ip


def probe(domain):
    res = {"local": {"code": 0, "ms": 0, "state": "dead"},
           "public": {"code": 0, "ms": 0, "state": "dead"},
           "dns_ip": "", "dns_ok": False, "tls_days": None}

    for scheme, cls, port in (("http", http.client.HTTPConnection, 80),
                              ("https", http.client.HTTPSConnection, 443)):
        t0 = time.time()
        conn = None
        try:
            kw = {"timeout": 5}
            if scheme == "https":
                kw["context"] = ssl._create_unverified_context()
            conn = cls("127.0.0.1", port, **kw)
            conn.putrequest("GET", "/", skip_host=True, skip_accept_encoding=True)
            conn.putheader("Host", domain)
            conn.endheaders()
            resp = conn.getresponse()
            resp.read(64)
            res["local"] = {"code": resp.status, "ms": int((time.time() - t0) * 1000),
                            "state": state_of(resp.status)}
            break
        except Exception:
            continue
        finally:
            if conn is not None:
                try:
                    conn.close()
                except Exception:
                    pass

    try:
        dns_ip = socket.gethostbyname(domain)
    except OSError:
        dns_ip = ""
    res["dns_ip"] = dns_ip
    res["dns_ok"] = bool(dns_ip) and dns_ip == local_ip()

    if dns_ip:
        t0 = time.time()
        try:
            r = urlreq.urlopen(f"https://{domain}/", timeout=5)
            code = r.status
        except urlreq.HTTPError as e:
            code = e.code
        except Exception:
            code = 0
        res["public"] = {"code": code, "ms": int((time.time() - t0) * 1000), "state": state_of(code)}

    try:
        ctx = ssl.create_default_context()
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
        with socket.create_connection(("127.0.0.1", 443), timeout=4) as sock:
            with ctx.wrap_socket(sock, server_hostname=domain) as ss:
                der = ss.getpeercert(binary_form=True)
        if der:
            pem = ssl.DER_cert_to_PEM_cert(der)
            out = subprocess.run(["openssl", "x509", "-noout", "-enddate"], input=pem,
                                 capture_output=True, text=True, timeout=5).stdout
            na = out.strip().split("=", 1)[1]
            expiry = time.mktime(time.strptime(na, "%b %d %H:%M:%S %Y %Z"))
            res["tls_days"] = int((expiry - time.time()) // 86400)
    except Exception:
        pass
    return res


def probe_loop():
    while True:
        try:
            for site in list_sites():
                with probes_lock:
                    probes[site["domain"]] = probe(site["domain"])
        except Exception:
            pass
        time.sleep(PROBE_INTERVAL)


# ---------------------------------------------------------------- system status
def cpu_pct():
    global _cpu_prev
    try:
        parts = Path("/proc/stat").read_text().splitlines()[0].split()[1:]
        vals = [int(x) for x in parts]
        idle = vals[3] + (vals[4] if len(vals) > 4 else 0)
        total = sum(vals)
    except (OSError, ValueError, IndexError):
        return None
    global_used = None
    if _cpu_prev:
        pi, pt = _cpu_prev
        d_total, d_idle = total - pt, idle - pi
        if d_total > 0:
            global_used = round((1 - d_idle / d_total) * 100, 1)
    _cpu_prev = (idle, total)
    return global_used


def sys_status():
    du = shutil.disk_usage("/")
    mem = {"total": None, "available": None}
    try:
        for line in Path("/proc/meminfo").read_text().splitlines():
            k, v = line.split(":", 1)
            if k in ("MemTotal", "MemAvailable"):
                mem[k.replace("Mem", "").lower()] = int(v.strip().split()[0]) * 1024
    except (OSError, ValueError, IndexError):
        pass
    uptime = None
    try:
        uptime = round(float(Path("/proc/uptime").read_text().split()[0]))
    except (OSError, ValueError, IndexError):
        pass
    return {
        "disk": {"total": du.total, "used": du.used, "free": du.free,
                 "pct": round(du.used / du.total * 100, 1)},
        "mem": mem,
        "load": [round(x, 2) for x in os.getloadavg()],
        "cpu": cpu_pct(),
        "uptime": uptime,
        "public_ip": local_ip(),
    }


# ---------------------------------------------------------------- detection
def detect():
    if time.time() - detect_cache["t"] < 60 and detect_cache["data"]:
        return detect_cache["data"]
    try:
        out = subprocess.run(["bash", SETUP, "detect", "--json"],
                             capture_output=True, text=True, timeout=120)
        data = json.loads(out.stdout)
    except Exception as e:
        data = {"error": str(e)}
    detect_cache.update(t=time.time(), data=data)
    return data


# ---------------------------------------------------------------- actions
ENV_MAP = {"domain": "SITE_DOMAIN", "type": "SITE_TYPE", "repo": "SITE_REPO_URL",
           "repoPath": "SITE_REPO_PATH", "db": "SITE_DB", "public": "SITE_PUBLIC_REL",
           "appDir": "SITE_APP_DIR", "port": "SITE_PORT", "appUser": "SITE_APP_USER",
           "backend": "SITE_BACKEND_REL", "dist": "SITE_DIST_REL",
           "apiPrefix": "SITE_API_PREFIX", "npmScript": "SITE_NPM_SCRIPT",
           "pythonExec": "SITE_PYTHON_EXEC", "github": "GITHUB_REPO"}


def action_cmd(name, p):
    if name == "install":
        return ["bash", SETUP, "install", p.get("tool", "")], {}
    if name == "add_site":
        env = {ENV_MAP[k]: str(v) for k, v in p.items() if k in ENV_MAP and v}
        return ["bash", SETUP, "site-add"], env
    if name == "deploy":
        return ["bash", SETUP, "deploy", p.get("domain", "")], {}
    if name == "restart":
        return ["systemctl", "restart", p.get("service", "")], {}
    if name == "ufw":
        return ["bash", "-c",
                "ufw allow OpenSSH && ufw allow 'Nginx Full' && ufw --force enable"], {}
    if name == "cicd":
        return ["bash", SETUP, "cicd"], {}
    raise ValueError(f"unknown action '{name}'")


def start_action(name, params):
    aid = uuid.uuid4().hex[:12]
    q = collections.deque(maxlen=5000)
    cond = threading.Condition()
    st = {"done": False}
    actions[aid] = (q, cond, st)
    threading.Thread(target=_action_worker, args=(aid, name, dict(params), q, cond, st),
                     daemon=True).start()
    return aid


def _action_worker(aid, name, params, q, cond, st):
    def emit(ev):
        with cond:
            q.append(ev)
            cond.notify_all()

    try:
        cmd, extra_env = action_cmd(name, params)
        env = dict(os.environ, NONINTERACTIVE="1", DEBIAN_FRONTEND="noninteractive", **extra_env)
        emit({"type": "start", "name": name, "cmd": " ".join(cmd)})
        proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True, bufsize=1, env=env)
        for line in proc.stdout:
            emit({"type": "log", "line": line.rstrip("\n")})
        code = proc.wait()
        emit({"type": "done", "code": code})
        target = params.get("domain") or params.get("tool") or ""
        append_event(name if code == 0 else name + "_failed", target,
                     "exit " + str(code))
    except Exception as e:
        emit({"type": "done", "code": 1, "error": str(e)})
        append_event(name + "_failed", params.get("domain", ""), str(e))
    finally:
        with cond:
            st["done"] = True
            cond.notify_all()


# ---------------------------------------------------------------- GitHub mirror
def gh_headers():
    try:
        token = GH_TOKEN_FILE.read_text().strip()
    except OSError:
        token = ""
    if not token:
        return None
    return {"Authorization": f"Bearer {token}",
            "Accept": "application/vnd.github+json",
            "User-Agent": "vps-panel"}


def gh_api(path, ttl):
    key = path
    hit = gh_cache.get(key)
    now = time.time()
    if hit and now - hit[0] < ttl:
        return hit[1]
    hdrs = gh_headers()
    if not hdrs:
        return {"enabled": False, "reason": "no PAT (paste one into /etc/vps-panel/github.token)"}
    try:
        req = urlreq.Request(f"https://api.github.com{path}", headers=hdrs)
        data = json.loads(urlreq.urlopen(req, timeout=10).read().decode())
        gh_cache[key] = (now, data)
        return data
    except Exception as e:
        return {"error": str(e)}


def gh_runs(domain):
    meta = read_meta(domain)
    repo = meta.get("GITHUB_REPO", "")
    if not repo:
        return {"enabled": False, "reason": "no GitHub repo set for this site"}
    data = gh_api(f"/repos/{repo}/actions/runs?per_page=5", 15)
    if data.get("enabled") is False or "error" in data or "workflow_runs" not in data:
        return data
    runs = [{"id": r["id"], "run_number": r["run_number"], "status": r["status"],
             "conclusion": r["conclusion"], "branch": r["head_branch"],
             "event": r["event"], "created_at": r["created_at"],
             "html_url": r["html_url"], "repo": repo}
            for r in data["workflow_runs"]]
    active = any(r["status"] in ("queued", "in_progress") for r in runs)
    return {"enabled": True, "runs": runs, "active": active}


def gh_jobs(repo, run_id):
    data = gh_api(f"/repos/{repo}/actions/runs/{run_id}/jobs", 15)
    if "error" in data or data.get("enabled") is False or "jobs" not in data:
        return data
    return {"jobs": [{"name": j["name"], "status": j["status"], "conclusion": j["conclusion"],
                      "steps": [{"name": s["name"], "status": s["status"],
                                 "conclusion": s["conclusion"]} for s in j.get("steps", [])]}
                     for j in data["jobs"]]}


# ---------------------------------------------------------------- logs
def tail_file(path, n=100):
    try:
        return Path(path).read_text(errors="replace").splitlines()[-n:]
    except OSError:
        return [f"(no such file: {path})"]


def logs(domain, kind):
    if kind in ("access", "error"):
        return tail_file(LOG_DIR / f"{domain}.{kind}.log")
    if kind == "journal":
        meta = read_meta(domain)
        svc = meta.get("SERVICE_NAME", "")
        if not svc:
            return ["(not a managed site with a service)"]
        try:
            out = subprocess.run(["journalctl", "-u", svc, "-n", "100", "--no-pager", "-o", "cat"],
                                 capture_output=True, text=True, timeout=15)
            return out.stdout.splitlines() or ["(empty journal)"]
        except OSError:
            return ["(journalctl unavailable)"]
    if kind == "deploy":
        return [f"{e['kind']}: {e['message']}" for e in read_events(50)
                if e.get("domain") == domain]
    return ["(unknown log kind)"]


# ---------------------------------------------------------------- auth
def parse_cookies(header):
    out = {}
    for part in (header or "").split(";"):
        if "=" in part:
            k, v = part.split("=", 1)
            out[k.strip()] = v.strip()
    return out


def read_token():
    try:
        return TOKEN_FILE.read_text().strip()
    except OSError:
        return ""


# ---------------------------------------------------------------- handler
class Handler(BaseHTTPRequestHandler):
    server_version = "vps-panel/1.0"
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        pass

    # -- helpers
    def _send(self, code, body, ctype="application/json", extra=None):
        if isinstance(body, (dict, list)):
            body = json.dumps(body).encode()
        elif isinstance(body, str):
            body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def _json(self, obj, code=200, cookie=None, extra=None):
        headers = dict(extra or {})
        if cookie:
            headers["Set-Cookie"] = cookie
        self._send(code, obj, extra=headers)

    def _err(self, msg, code=400, extra=None):
        self._json({"error": msg}, code, extra=extra)

    def _body(self):
        try:
            n = int(self.headers.get("Content-Length", 0))
            return json.loads(self.rfile.read(n) or b"{}")
        except (ValueError, json.JSONDecodeError):
            return {}

    def _authed(self):
        sid = parse_cookies(self.headers.get("Cookie")).get("panel_session")
        if not sid or sid not in sessions:
            return False
        if time.time() > sessions[sid]:
            sessions.pop(sid, None)
            return False
        return True

    def _static(self, rel):
        target = (STATIC / rel).resolve()
        if not str(target).startswith(str(STATIC.resolve())) or not target.is_file():
            return self._err("not found", 404)
        data = target.read_bytes()
        self._send(200, data, MIME.get(target.suffix, "application/octet-stream"))

    # -- routes
    def do_GET(self):
        u = urlparse(self.path)
        path, qs = u.path, parse_qs(u.query)
        try:
            if path == "/":
                return self._static("index.html")
            if path.startswith("/static/"):
                return self._static(path[len("/static/"):])
            if not path.startswith("/api/"):
                return self._err("not found", 404)
            if path != "/api/login" and not self._authed():
                return self._err("unauthorized", 401)

            if path == "/api/status":
                return self._json(sys_status())
            if path == "/api/sites":
                return self._json({"sites": list_sites()})
            if path == "/api/detect":
                return self._json(detect())
            if path == "/api/events":
                return self._json({"events": read_events()})
            if path == "/api/logs":
                domain = (qs.get("domain") or [""])[0]
                kind = (qs.get("kind") or ["error"])[0]
                if not re.fullmatch(r"[A-Za-z0-9.-]+", domain):
                    return self._err("bad domain")
                return self._json({"lines": logs(domain, kind)})
            if path == "/api/gh/runs":
                domain = (qs.get("domain") or [""])[0]
                if not re.fullmatch(r"[A-Za-z0-9.-]+", domain):
                    return self._err("bad domain")
                return self._json(gh_runs(domain))
            if path == "/api/gh/jobs":
                repo = (qs.get("repo") or [""])[0]
                run_id = (qs.get("run_id") or [""])[0]
                if not re.fullmatch(r"[A-Za-z0-9._/-]+", repo) or not run_id.isdigit():
                    return self._err("bad params")
                return self._json(gh_jobs(repo, run_id))
            m = re.fullmatch(r"/api/stream/([0-9a-f]+)", path)
            if m:
                return self._stream(m.group(1))
            return self._err("not found", 404)
        except (BrokenPipeError, ConnectionResetError):
            pass
        except Exception:
            traceback.print_exc()
            try:
                self._err("internal error", 500)
            except Exception:
                pass

    def do_POST(self):
        try:
            if self.path == "/api/login":
                return self._login(self._body())
            if not self._authed():
                return self._err("unauthorized", 401)
            if self.path == "/api/action":
                body = self._body()
                name = body.get("name", "")
                params = body.get("params") or {}
                if name == "restart" and not re.fullmatch(r"[a-zA-Z0-9@._-]+", params.get("service", "")):
                    return self._err("bad service name")
                if name == "deploy" and not re.fullmatch(r"[A-Za-z0-9.-]+", params.get("domain", "")):
                    return self._err("bad domain")
                aid = start_action(name, params)
                return self._json({"id": aid})
            return self._err("not found", 404)
        except (BrokenPipeError, ConnectionResetError):
            pass
        except Exception:
            traceback.print_exc()
            try:
                self._err("internal error", 500)
            except Exception:
                pass

    # -- login
    def _login(self, body):
        ip = self.client_address[0]
        count, locked_until = login_fails.get(ip, [0, 0.0])
        now = time.time()
        if now < locked_until:
            return self._err(f"locked out, retry in {int(locked_until - now)}s", 429)
        token = read_token()
        if not token:
            return self._err("no token file on server (/etc/vps-panel/token)", 500)
        if hmac.compare_digest(str(body.get("token", "")), token):
            login_fails.pop(ip, None)
            sid = uuid.uuid4().hex
            sessions[sid] = now + SESSION_TTL
            for k in [k for k, v in sessions.items() if v < now]:
                sessions.pop(k, None)
            cookie = f"panel_session={sid}; HttpOnly; Path=/; Max-Age={SESSION_TTL}; SameSite=Strict"
            append_event("login", "", ip)
            return self._json({"ok": True}, cookie=cookie)
        count += 1
        lock = now + LOCK_SECS if count >= LOCK_COUNT else 0
        login_fails[ip] = [count, lock]
        msg = "locked out 10 min" if lock else f"wrong token ({count}/{LOCK_COUNT})"
        return self._err(msg, 403)

    # -- SSE stream of an action's events
    def _stream(self, aid):
        entry = actions.get(aid)
        if not entry:
            return self._err("unknown action id", 404)
        q, cond, st = entry
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.end_headers()
        idx = 0
        try:
            while True:
                with cond:
                    if idx >= len(q) and not st["done"]:
                        cond.wait(timeout=15)
                    snap = list(q)
                while idx < len(snap):
                    self.wfile.write(b"data: " + json.dumps(snap[idx]).encode() + b"\n\n")
                    idx += 1
                if idx >= len(snap) and st["done"]:
                    break
        except (BrokenPipeError, ConnectionResetError):
            pass


def main():
    threading.Thread(target=probe_loop, daemon=True).start()
    srv = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    print(f"vps-panel listening on :{PORT}", flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
