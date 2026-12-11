# Getting started

Fresh Ubuntu 24.04 VPS → managed web server. All commands run as root via `sudo`.

## Prerequisites

- Ubuntu 24.04 VPS, reachable over SSH as root.
- A domain you control (DNS can be pointed later; HTTPS is deferred until then).

## 1. Get the script onto the VPS

```bash
git clone https://github.com/giangvincent/vps-monitoring.git
cd vps-monitoring
```

(or `scp` the repo). Then install the **Base stack**:

```bash
sudo bash vps-site-setup.sh setup
```

`setup` runs `apt-get update` + `apt-get upgrade -y` and installs the **Base stack**: Nginx, MariaDB, PostgreSQL, PHP 8.3-FPM + extensions, Composer, Node.js 24 (via NodeSource), Python 3, Certbot — plus the **Deploy user** (`deploy`). It enables nginx, mariadb, postgresql, php8.3-fpm. Allow several minutes (network-dependent).

At the end it prints the **Deploy user**'s public key once:

```
Deploy public key — add it on GitHub (repo Deploy keys, or account SSH keys):
ssh-ed25519 ... vps-deploy-<host>
```

Copy it before the terminal scrolls — CI/CD will not work until it is added to the GitHub repo.

`setup` also prints two warnings (do not skip):

```
WARNING: Firewall was not enabled automatically to avoid locking you out. After confirming SSH access, run: ufw allow OpenSSH && ufw allow 'Nginx Full' && ufw enable
WARNING: Run mariadb-secure-installation and configure off-server backups before production use.
```

## 2. Provision a site

Interactive (menu):

```bash
sudo bash vps-site-setup.sh site-add
```

Non-interactive (verified sequence):

```bash
sudo SITE_DOMAIN=docs-test.local SITE_TYPE=3 SITE_DB=none bash vps-site-setup.sh site-add
```

The domain can also be a positional argument — `sudo bash vps-site-setup.sh site-add docs-test.local` — with the other `SITE_*` env vars (`SITE_TYPE`, `SITE_DB`, …) unchanged.

Pass `SITE_DOMAIN` *after* `sudo` — sudo strips exported env vars by default (see `resolve_site_domain`: the positional argument wins, then `SITE_DOMAIN`).

What `site-add` creates:

- Nginx config at `/etc/nginx/sites-available/<domain>`, symlinked into `/etc/nginx/sites-enabled/`.
- A systemd unit for types that run a service (`node-<domain>` / `python-<domain>`), with dots and hyphens in the domain mapped to hyphens.
- **Site metadata** at `/var/lib/vps-site-setup/sites/<domain>.meta`.
- A **Workflow** at `/root/github-workflows/<domain>-deploy.yml`.
- An optional per-site database (when `SITE_DB=mariadb|postgres`): DB + user created, credentials printed once and stored in the meta file.
- For type 1 with an existing `.env`, DB credentials are appended to `<site_dir>/.env`.

In non-interactive mode HTTPS is skipped with:

```
WARNING: HTTPS skipped in non-interactive mode. After DNS is correct: sudo certbot --nginx -d <domain>
```

Run that after DNS points at the VPS.

## 3. Local deploy

```bash
sudo bash vps-site-setup.sh deploy <domain>
```

Runs the same steps as the generated **Workflow** on the VPS as the `deploy` user (requires the site to be a **Managed site**).

## 4. Verify after provisioning

```bash
sudo nginx -t
curl -s -H 'Host: <domain>' http://127.0.0.1/
sudo tail -n 100 /var/log/nginx/<domain>.error.log
```

`nginx -t` must report `syntax is ok` / `test is successful`. A 200 with the placeholder HTML confirms the vhost is wired. Check the error log for any remaining issue.

## Next steps

- Web UI: [docs/panel.md](panel.md)
- GitHub Actions pipeline: [docs/cicd.md](cicd.md)
- Site type reference: [docs/site-types.md](site-types.md)
- Troubleshooting: [docs/troubleshooting.md](troubleshooting.md)