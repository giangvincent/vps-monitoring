# Panel user guide

The **Panel** is the VPS Monitor web UI (`panel/app.py`): a token-authed, stdlib-only Python server on port 9001 that drives system actions by shelling out to `vps-site-setup.sh`.

## Install

```bash
sudo bash vps-site-setup.sh panel
```

This installs the app to `/opt/vps-panel`, the script to `/opt/vps-site-setup/vps-site-setup.sh`, the config dir `/etc/vps-panel`, the data dir `/var/lib/vps-panel`, and the `vps-panel` systemd unit. If `ufw` is active it opens the panel port. At the end it prints the URL and the token **once**:

- Token file: `/etc/vps-panel/token` (mode 600).
- GitHub PAT placeholder: `/etc/vps-panel/github.token` (empty, mode 600) — paste a read-only PAT here for the GitHub Actions mirror.

The panel runs as **root by design** (it must drive system actions). It serves plain HTTP on `:9001` — keep it behind a firewall or reverse proxy if you expose it.

## Login

![token unlock gate](images/panel-login.png)

Paste the token from install. Auth uses `hmac.compare_digest` against `/etc/vps-panel/token`; on success it sets a `panel_session` cookie valid for 24 h (`HttpOnly; Path=/; Max-Age=86400; SameSite=Strict`). Five failed logins from one IP trigger a 10-minute lockout for that IP.

## Tabs

- **Overview** — system cards (Disk, Memory, Load average, Uptime + public IP) plus mini-stats in the header. Probes refresh every 60 s; status every 15 s.
  ![system cards + sites table + events](images/panel-overview.png)
- **Sites** — the Nginx sites table with probe columns **Local / Public / DNS / TLS / Size / DB** and per-site actions **Restart / Deploy / Access / Error / Journal**.
  ![Sites tab](images/panel-sites.png)
- **Setup** — stack detection table (Nginx, MariaDB, PostgreSQL, PHP 8.3 + extensions, Composer, Git, Node.js, npm, Python 3, Certbot, with install buttons for missing ones), security cards (Firewall (ufw) with its warning, GitHub Actions CI/CD), and the **Add a site** form (Hostname, Git URL, Type, Database, GitHub repo) → **Provision site**.
  ![provision success](images/panel-action.png)
  ![provision failure with full streamed log](images/panel-action-log.png)
- **Deploys** — GitHub Actions mirror: recent workflow runs + job steps for a site with a GitHub repo, plus **Deploy now (local)**.
- **Events** — event feed (append-only ring buffer, last 200 events).

### Probe states

`state_of()` in `panel/app.py` maps an HTTP status to a probe state:

- `dead` — no answer / connection failed (code 0).
- `live` — `200 <= code < 400`.
- `up` — `401` or `403` (reachable but gated).
- `error` — anything else.

Local probe tries HTTP then HTTPS on `127.0.0.1`; public probe issues HTTPS when DNS resolves and the DNS IP equals the VPS public IP; DNS shows "pointed" when they match; TLS shows days until expiry (via `openssl`).

## Actions

Actions are subprocesses of `/opt/vps-site-setup/vps-site-setup.sh` (or `systemctl`/`ufw` for restart/ufw) launched with `NONINTERACTIVE=1` and `DEBIAN_FRONTEND=noninteractive`. Each streams NDJSON over SSE to the browser's live log panel and ends with an exit code (`0` = done, non-zero = FAILED). Action names: `install`, `add_site`, `deploy`, `restart`, `ufw`, `cicd`.

The **Provision site** form maps to environment variables (`ENV_MAP`): `domain`→`SITE_DOMAIN`, `type`→`SITE_TYPE`, `repo`→`SITE_REPO_URL`, `db`→`SITE_DB`, `github`→`GITHUB_REPO`. Auto-detect requires a Git URL (or pick a type manually).

Known product bug: provisioning **PHP types (1, 5)** fails `nginx -t` (duplicate `try_files` from `snippets/fastcgi-php.conf`) — issue [#7](https://github.com/giangvincent/vps-monitoring/issues/7). The panel's Provision action surfaces the failure in the streamed log (screenshot `images/panel-action-log.png`). Static (type 3) provisioning succeeds.

## GitHub Actions mirror

Needs a read-only PAT in `/etc/vps-panel/github.token` and a GitHub repo set per site (`GITHUB_REPO` / the panel form's GitHub repo field). Shows the last 5 workflow runs and their job steps; **Deploy now (local)** runs the local deploy (`script deploy <domain>`).

Known product bug: the runs/jobs endpoints currently crash with a `NameError` (`gh_cache` is used but never initialized) — issue [#8](https://github.com/giangvincent/vps-monitoring/issues/8). **Deploy now (local)** works regardless.

## Configuration

- `PANEL_PORT` env var (default `9001`).
- Optional overrides: `PANEL_SETUP_SCRIPT` (default `/opt/vps-site-setup/vps-site-setup.sh`), `PANEL_TOKEN_FILE` (default `/etc/vps-panel/token`).
- Data: events in `/var/lib/vps-panel/events.jsonl`; site metadata read from `/var/lib/vps-site-setup/sites/*.meta`.

## Restart / stop

```bash
systemctl {status|restart|stop} vps-panel
```