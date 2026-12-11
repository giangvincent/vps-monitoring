# Troubleshooting

## PHP types 1 and 5 failed `nginx -t` (issue #7, fixed)

- **Symptom (no longer reproducible on current main):** `site-add` (or panel "Provision site") for type 1/5 exited with:
  ```
  [emerg] …: "try_files" directive is duplicate in /etc/nginx/snippets/fastcgi-php.conf:5
  nginx: configuration file /etc/nginx/nginx.conf test failed
  ERROR: Nginx validation failed. Removed enabled symlink; inspect /etc/nginx/sites-available/<domain>.
  ```
- **Cause:** the generated `location ~ \.php$` block set `try_files $uri =404;` **and** `include snippets/fastcgi-php.conf;`, whose own `try_files` conflicts.
- **Fix:** the hand-written `try_files` was removed; the block now uses the snippet's `try_files` plus `fastcgi_pass`. If you hit it on an older checkout, edit `/etc/nginx/sites-available/<domain>`, keep only one `try_files`, then `sudo nginx -t && sudo systemctl reload nginx`.
- **Status:** fixed. Issue: https://github.com/giangvincent/vps-monitoring/issues/7

## Firewall not auto-enabled

`setup` deliberately does not enable ufw. Exact commands (run after confirming SSH access):

```bash
ufw allow OpenSSH && ufw allow 'Nginx Full' && ufw enable
```

Lock-out warning: enabling ufw without the `OpenSSH` rule locks you out of the VPS. Skipping leaves the VPS open.

## MariaDB hardening

`setup` prints: "Run mariadb-secure-installation and configure off-server backups before production use." Run `sudo mariadb-secure-installation`.

MySQL Community conflict purge: if MySQL Community packages are detected (`mysql-server`/`mysql-client`/`mysql-community-*`), `setup` removes them (`apt-get remove --purge`) while preserving the data dir, because MariaDB and MySQL Community share socket, data dir, port and config. MariaDB is the only supported database server.

## HTTPS before DNS

In non-interactive mode `site-add` skips HTTPS and prints:

```
WARNING: HTTPS skipped in non-interactive mode. After DNS is correct: sudo certbot --nginx -d <domain>
```

(Interactive mode prints `HTTPS skipped. After DNS is correct: sudo certbot --nginx -d <domain>` instead.) DNS must resolve to the VPS before running certbot; otherwise issuance fails. Then run `sudo certbot --nginx -d <domain>`.

## Panel

- Token file: `/etc/vps-panel/token`. 5 failed logins → 10-minute IP lockout. Provisioning failures surface in the panel's streamed action log — see `images/panel-action-log.png`.
- "no token file on server (/etc/vps-panel/token)" error means the panel is not installed (or the token file is missing/empty). Install with `sudo bash vps-site-setup.sh panel`.
- Port: 9001. Service: `vps-panel` (`systemctl {status|restart|stop} vps-panel`).

## Site probes (panel)

`state_of(code)` in `panel/app.py`:

- `dead` — HTTP code `0` (connection failed / no response).
- `live` — `200`–`399`.
- `up` — `401` or `403`.
- `error` — any other code.

Local probe hits `127.0.0.1:80` (then `:443`) with the site's `Host` header. Public probe runs only when an A record exists. `dns_ok` is true when the resolved IP equals the VPS public IP. "No A record" → `dns_ip` empty → public probe not attempted. Public `dead` while local `live` means DNS is not pointing at this VPS.

## Logs

- Nginx: `/var/log/nginx/<domain>.access.log`, `/var/log/nginx/<domain>.error.log`.
- Service: `journalctl -u <service> -n 100 --no-pager` (service names `node-<domain>` / `python-<domain>`).
- Stack state: `sudo bash vps-site-setup.sh detect` (or `detect --json`).

## Replacing an existing site

`site-add` refuses to overwrite: if `/etc/nginx/sites-available/<domain>` or the enabled symlink exists it dies with "A site config already exists for <domain>." To replace:

```bash
sudo rm -f /etc/nginx/sites-enabled/<domain> /etc/nginx/sites-available/<domain>
sudo bash vps-site-setup.sh site-add   # or with env vars
```

Optionally remove the old **site metadata** (`/var/lib/vps-site-setup/sites/<domain>.meta`) and **Workflow** (`/root/github-workflows/<domain>-deploy.yml`) first. Then re-provision.