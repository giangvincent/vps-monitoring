# CI/CD (GitHub Actions)

`sudo bash vps-site-setup.sh cicd` prepares the VPS for GitHub Actions deploys. It is non-interactive (`NONINTERACTIVE=1`).

## What it creates

1. **Deploy user** (`deploy`): reused if it exists, otherwise created and added to `www-data`.
2. Empty `authorized_keys` at `/home/deploy/.ssh/authorized_keys` (to be filled by you).
3. Sudoers drop-in `/etc/sudoers.d/deploy-web` (mode `440`), validated with `visudo -cf`. The exact `WEB_DEPLOY` command alias:

```
Cmnd_Alias WEB_DEPLOY = \
    /bin/systemctl reload php8.3-fpm, \
    /bin/systemctl restart php8.3-fpm, \
    /bin/systemctl reload nginx, \
    /bin/systemctl restart nginx, \
    /bin/systemctl restart node-*, \
    /bin/systemctl restart python-*, \
    /bin/chown -R www-data\:www-data /var/www/*
```

(PHP version comes from `detect_php_version`; on Ubuntu 24.04 it is `8.3`.)

4. Regenerates the **Workflow** for every **Managed site** into `/root/github-workflows/<domain>-deploy.yml`. If none exist yet: "No sites tracked yet. Add a site with option 2, then re-run this option to generate its workflow."

## Setup checklist (printed by the script)

1. Generate a dedicated key pair on your local machine:

   ```bash
   ssh-keygen -t ed25519 -C "github-actions-deploy" -f ./deploy_key -N ""
   ```

2. Paste the public key into `/home/deploy/.ssh/authorized_keys` on the VPS:

   ```bash
   sudo -u deploy nano /home/deploy/.ssh/authorized_keys
   ```

3. Add these GitHub secrets (Settings → Secrets and variables → Actions):

   - `VPS_HOST` = the VPS public IP (printed by the script)
   - `VPS_USER` = `deploy`
   - `VPS_PORT` = SSH port (printed by the script, default 22)
   - `VPS_SSH_KEY` = contents of `./deploy_key`

4. Copy a workflow into the site repo:

   ```bash
   cp /root/github-workflows/<domain>-deploy.yml <repo>/.github/workflows/deploy.yml
   ```

   Then commit + merge to `main` to trigger the first deployment.

5. Private repo: add a separate deploy key (repo Settings → Deploy keys), save the private half to `/home/deploy/.ssh/id_ed25519`, `chmod 600`.

6. Test the SSH path locally (should print `deploy`):

   ```bash
   ssh -i ./deploy_key -p <port> deploy@<vps-ip> whoami
   ```

## What each generated Workflow does

All use `appleboy/ssh-action@v1.0.3` with `host/username/key/port` from the four secrets above, then `set -e` and `cd` into the working dir.

- Type 1 (Laravel): `git pull origin main`; `composer install --no-dev --optimize-autoloader`; `php artisan migrate --force`; `config:cache` / `route:cache` / `view:cache`; `chown -R www-data:www-data storage bootstrap/cache`; `systemctl reload php<ver>-fpm`.
- Type 2 (Node.js): `git pull`; `npm ci --omit=dev`; `systemctl restart <service>`.
- Type 3 (static): `git pull`; `npm ci`; `npm run build`; `chown -R www-data:www-data <public_dir>`.
- Type 4 (Vite + Node): frontend `git pull`/`npm ci`/`npm run build`/`chown`; backend `npm ci --omit=dev`; `systemctl restart <service>`.
- Type 5 (Laravel + Python): Laravel steps (migrate, caches, chown, php-fpm reload); then `cd <python_dir>`; `./venv/bin/pip install -r requirements.txt`; `systemctl restart <service>`.
- Type 6 (Python): `git pull`; `./venv/bin/pip install -r requirements.txt`; `systemctl restart <service>`.

## Honest boundary

Verified only in a container (issue #2): secrets, the real SSH path, DNS, HTTPS and an actual runner deploy are **not** verifiable without a real GitHub repository, a GitHub-hosted runner and a public VPS endpoint. The checklist above is the manual part you must complete yourself. PHP types 1 and 5 are additionally blocked by the known issue #7.