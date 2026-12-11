# Architecture

## Overview

```mermaid
flowchart LR
  CLI["vps-site-setup.sh\n(CLI + engine)"] <--> META["site metadata\n/var/lib/vps-site-setup/sites/*.meta"]
  META <--> NGINX["Nginx sites-enabled\n+ systemd units"]
  NGINX <--> PANEL["Panel\npanel/app.py\n(subprocess + SSE)"]
  PANEL <--> BROWSER["Browser"]
  RUNNER["GitHub Actions runner"] -- "SSH as deploy user" --> DEPLOY["Deploy user"]
  DEPLOY -.-> NGINX
```

## Components

### `vps-site-setup.sh` (CLI + engine, ~1300 lines)

Commands (from `usage()`):

| Command | Purpose |
|---|---|
| (none) / `menu` | interactive menu |
| `setup` | base stack + git/deploy key |
| `panel` | install the web panel |
| `all` | setup + panel |
| `detect [--json]` | installed-stack detection |
| `install <tool>` | `nginx\|mariadb\|postgresql\|php\|composer\|git\|node\|python\|certbot\|all` |
| `site-add <domain>` | non-interactive site provisioning |
| `deploy <domain>` | run the site's deploy steps locally |
| `cicd` | GitHub Actions CI/CD preparation |
| `help` | usage |

Functions of note:

- `ask_var` — env var wins, then interactive prompt, then default (indirect expansion `${!name}`).
- `choose_site_type` — prints its menu to **stderr** so stdout carries only the selected type.
- `detect_repo_type` — derives a **Site type** (1–6) from a cloned repo's files.
- `provision_db` — creates per-site MariaDB/PostgreSQL DB + user; sets `DB_ENGINE/DB_NAME/DB_USER/DB_PASS`.
- `save_site_meta` — writes the **site metadata** file (`%q`-quoted key=value).
- `generate_workflow_for_site` — writes `/root/github-workflows/<domain>-deploy.yml` from a per-type template.
- `fix_web_ownership` — `deploy:www-data`, setgid dirs `2750`, files `640`.
- `prepare_cicd` — creates the deploy user, writes the sudoers drop-in, regenerates workflows.

Key paths: `NGINX_AVAILABLE`/`NGINX_ENABLED`, `WEB_ROOT=/var/www`, `SITES_META_DIR=/var/lib/vps-site-setup/sites`, `WORKFLOW_DIR=/root/github-workflows`, `DEPLOY_USER=deploy`, `PANEL_DIR=/opt/vps-panel`.

### The Panel (`panel/app.py`, ~700 lines, stdlib only)

`ThreadingHTTPServer` on `0.0.0.0:${PANEL_PORT}` (default 9001). Routes:

- `GET /`, `/static/*` — static assets.
- `POST /api/login` — token auth.
- `GET /api/status` — system status.
- `GET /api/sites` — sites + probes.
- `GET /api/detect` — stack detection.
- `GET /api/events` — event feed.
- `GET /api/logs?domain=&kind=` — access/error/journal/deploy logs.
- `GET /api/gh/runs?domain=` — recent workflow runs.
- `GET /api/gh/jobs?repo=&run_id=` — job steps.
- `POST /api/action` — start an action (returns `{id}`).
- `GET /api/stream/<id>` — SSE stream of an action's events.

Action worker threads run subprocesses and emit `start`/`log`/`done` events. The events log is `events.jsonl` (ring buffer, last 200). Probes run every 60 s: local HTTPS/HTTP on `127.0.0.1`, DNS check against the public IP, TLS expiry via `openssl`. Caches: detection 60 s, public IP 300 s, dir size 300 s, GitHub 15 s.

### Site metadata

Format: `key=value` with bash `printf %q` quoting (panel's `read_meta` decodes `$'…'`). Keys:

`TYPE`, `DOMAIN`, `SITE_DIR`, `APP_DIR`, `PUBLIC_DIR`, `BACKEND_DIR`, `PYTHON_DIR`, `SERVICE_NAME`, `PHP_VERSION`, `BRANCH`, `GITHUB_REPO`, `DB_ENGINE`, `DB_NAME`, `DB_USER`, `DB_PASS`.

Only sites with a `.meta` file are **Managed sites** and get local deploys, workflow regeneration, and DB info in the Panel. File mode `640`.

### Tests (`tests/vps_site_setup_test.sh`)

Regression tests for `ask_var` indirect expansion, `choose_site_type` stdout cleanliness, `DB_*` defaults under `set -u`, plus `resolve_site_domain` and the `site-add` no-domain error message.

### Workflow generation flow

Workflows are generated per site at provision time (`add_site` → `generate_workflow_for_site`) and in bulk during `cicd` (`prepare_cicd` loops over `*.meta`; `regenerate_workflows` does the same). One template per **Site type** (1–6). Output: `/root/github-workflows/<domain>-deploy.yml`, to be copied to `.github/workflows/deploy.yml`.

## Security model

- **Token → session**: token in `/etc/vps-panel/token` (600); `hmac.compare_digest`; 24 h session cookie (`HttpOnly`, `SameSite=Strict`); 5 failed logins → 10 min lockout per IP.
- **Sudoers**: `prepare_cicd` writes `/etc/sudoers.d/deploy-web` defining `Cmnd_Alias WEB_DEPLOY` limited to `systemctl reload/restart php*-fpm`, `systemctl reload/restart nginx`, `systemctl restart node-*`, `systemctl restart python-*`, and `chown -R www-data:www-data /var/www/*`; the deploy user gets `NOPASSWD: WEB_DEPLOY`.
- **Ownership**: site dirs owned `deploy:www-data`, directories `2750` (setgid), files `640`.
- The Panel runs as root by design.