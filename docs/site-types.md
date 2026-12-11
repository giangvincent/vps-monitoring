# Site types

**Site type** is one of six application shapes the script provisions. Menu wording (from `choose_site_type`):

```
  1) PHP / Laravel only (PHP-FPM)
  2) Node.js standalone (Nginx reverse proxy + systemd)
  3) Static frontend only (Vue/React/Vite build served by Nginx)
  4) Vite frontend + Node.js backend in same project (SPA + API)
  5) Laravel + Python service in same project (PHP app + Python sidecar)
  6) Python standalone (Nginx reverse proxy + systemd)
  auto) detect from a cloned repo
```

## Common env vars (non-interactive)

`SITE_DOMAIN`, `SITE_TYPE` (`1`-`6` or `auto`, default `auto`), `SITE_REPO_URL`, `SITE_REPO_PATH`, `SITE_DB` (`mariadb`|`postgres`|`none`, default `none`), `SITE_PUBLIC_REL`, `SITE_APP_DIR`, `SITE_PORT`, `SITE_APP_USER`, `SITE_BACKEND_REL`, `SITE_DIST_REL`, `SITE_API_PREFIX`, `SITE_NPM_SCRIPT`, `SITE_PYTHON_EXEC`, `SITE_PYTHON_REL` (used by type 5, default `python`), `GITHUB_REPO`. Values are read by `ask_var`: an env var wins over the prompt default; unset/empty falls back to the default.

## Type 1 — PHP / Laravel only (PHP-FPM)

- Nginx: `root <public_dir>`; `location / { try_files $uri $uri/ /index.php?$query_string; }`; `location ~ \.php$ { try_files $uri =404; include snippets/fastcgi-php.conf; fastcgi_pass unix:/run/php/php8.3-fpm.sock; }`.
- No systemd unit. PHP-FPM socket `/run/php/php8.3-fpm.sock`.
- `SITE_PUBLIC_REL` (default `public`); `public_dir = site_dir/<rel>`. Placeholder `index.php` created if missing.
- Env: `SITE_PUBLIC_REL`. DB credentials appended to `<site_dir>/.env` when it exists.
- ⚠ Types 1 and 5 are currently broken — see Known issue below.

## Type 2 — Node.js standalone

- Nginx: reverse proxy to `http://127.0.0.1:<port>` (Upgrade/Connection headers).
- Systemd unit `node-<domain>` (dots/hyphens → hyphens), `WorkingDirectory=<app_dir>`, `ExecStart=<npm> start`, env `NODE_ENV=production`, `PORT=<port>`.
- Env: `SITE_APP_DIR` (default `site_dir`), `SITE_PORT` (default `3001`), `SITE_APP_USER` (default `deploy`).
- `app_dir` must be under `/var/www`.

## Type 3 — Static frontend only

- Nginx: `root <public_dir>` (default `dist`, or `build` if only `build/` exists); `location / { try_files $uri $uri/ /index.html; }`.
- No systemd unit. Placeholder `index.html` created if missing.
- Env: `SITE_DIST_REL` (default `dist`/`build`).
- Panel Deploy runs `npm ci && npm run build` in `site_dir`.

## Type 4 — Vite frontend + Node.js backend

- Nginx: serves SPA from `public_dir=<app_dir>/<dist>` (default `dist`); proxies `<api_prefix>` (default `/api`) to `http://127.0.0.1:<port>`; SPA fallback `try_files $uri $uri/ /index.html`.
- Systemd unit `node-<domain>`, `WorkingDirectory=<backend_dir>` (`app_dir/<backend_rel>`, default `server`), `ExecStart=<npm> run <npm_script>` (default `start`), env `NODE_ENV=production`, `PORT=<port>`.
- Env: `SITE_APP_DIR` (default `site_dir`), `SITE_BACKEND_REL` (default `server`), `SITE_DIST_REL` (default `dist`), `SITE_API_PREFIX` (default `/api`), `SITE_PORT` (default `3001`), `SITE_APP_USER` (default `deploy`), `SITE_NPM_SCRIPT` (default `start`).

## Type 5 — Laravel + Python service

- Nginx: serves PHP from `public_dir=<app_dir>/public`; proxies `<api_prefix>` (default `/python`) to `http://127.0.0.1:<port>`; `location / { try_files $uri $uri/ /index.php?$query_string; }`; PHP block with `snippets/fastcgi-php.conf` (see known issue).
- Systemd unit `python-<domain>`, `WorkingDirectory=<python_dir>` (`app_dir/<python_rel>`, default `python`), `ExecStart` default `python3 -m uvicorn main:app --host 127.0.0.1 --port <port>` (overridable via `SITE_PYTHON_EXEC`), port default `8000`.
- Env: `SITE_APP_DIR` (default `site_dir`), `SITE_PUBLIC_REL` (default `public`), `SITE_PYTHON_REL` (default `python`), `SITE_API_PREFIX` (default `/python`), `SITE_PORT` (default `8000`), `SITE_APP_USER` (default `deploy`), `SITE_PYTHON_EXEC`.
- ⚠ Types 1 and 5 are currently broken — see Known issue below.

## Type 6 — Python standalone

- Nginx: reverse proxy to `http://127.0.0.1:<port>`.
- Systemd unit `python-<domain>`, `WorkingDirectory=<app_dir>`, `ExecStart` default `python3 -m uvicorn main:app --host 127.0.0.1 --port <port>`, port default `8000`.
- Env: `SITE_APP_DIR` (default `site_dir`), `SITE_PORT` (default `8000`), `SITE_APP_USER` (default `deploy`), `SITE_PYTHON_EXEC`.

## `auto` detection (`detect_repo_type`)

Rules, evaluated on the cloned repo directory:

1. `has_php` if `composer.json` exists; `has_node` if `package.json`; `has_py` if `requirements.txt` or `pyproject.toml`.
2. `has_php && has_py` → `5`.
3. else `has_php` → `1`.
4. else `has_py` → `6`.
5. else `has_node`:
   - if `vite.config.*` exists: `server/` or `backend/` dir or `server.js` → `4`, else `3`.
   - else if `next.config.*` exists → `2`.
   - else if `package.json` contains a `"build"` script → `3`, else `2`.
6. else → `3`.

## Database

`SITE_DB=mariadb|postgres|none` (default `none`). When not `none`, `provision_db` creates DB + user:

- `DB_NAME` = domain with `.`/`-` → `_`, truncated to 48 chars.
- `DB_USER` = first 32 chars of `DB_NAME`.
- `DB_PASS` = `openssl rand -hex 16`.
- MariaDB: database + user@localhost granted all privileges.
- Postgres: role + database owned by the role.

Credentials are printed once (`host: 127.0.0.1  database: …  user: …  password: …`) and stored in the **site metadata** (mode `640`). For type 1 with an existing `.env`, they are appended.

## Systemd unit naming

`node-<domain>` / `python-<domain>`, where every `.` and `-` in the domain becomes `-` (e.g. `docs-test.local` → `node-docs-test-local`).

## Known issue: PHP types 1 and 5 fail `nginx -t` (issue #7)

**Status: open.** On stock Ubuntu 24.04, types 1 and 5 generate a `location ~ \.php$` block that contains both `try_files $uri =404;` and `include snippets/fastcgi-php.conf;`. Ubuntu's `snippets/fastcgi-php.conf` already defines its own `try_files`, so nginx reports:

```
2026/… [emerg] …: "try_files" directive is duplicate in /etc/nginx/snippets/fastcgi-php.conf:5
nginx: configuration file /etc/nginx/nginx.conf test failed
ERROR: Nginx validation failed. Removed enabled symlink; inspect /etc/nginx/sites-available/<domain>.
```

The enabled symlink is removed and the site is left unusable. `site-add` exits non-zero. Workaround until fixed: edit the generated conf to keep only one `try_files` (drop either the hand-written line or the `include`), then `sudo nginx -t && sudo systemctl reload nginx`. Types 2, 3, 4, 6 and `auto` (when not resolving to 1/5) are unaffected.

Issue: https://github.com/giangvincent/vps-monitoring/issues/7