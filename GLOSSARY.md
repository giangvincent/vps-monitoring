# VPS Site Setup

The context of provisioning a bare Ubuntu 24.04 VPS into a managed web server with Nginx, databases, per-site deploy pipelines, and a web panel. `vps-site-setup.sh` is the CLI and engine; the **Panel** is its web UI.

## Language

**Site type**:
One of six application shapes the script provisions: 1 PHP/Laravel, 2 Node.js standalone, 3 static frontend, 4 Vite + Node.js backend, 5 Laravel + Python service, 6 Python standalone. `auto` derives the type from a cloned repo's files.
_Avoid_: app kind, mode

**Provisioning**:
Creating a site end to end: Nginx config, systemd unit (when the type runs a service), optional per-site database, **site metadata**, and the deploy **Workflow**. Done by `site-add` on the CLI or "Provision site" in the **Panel**.
_Avoid_: site creation, setup of a site (reserved for the base stack)

**Managed site**:
A site whose **site metadata** file exists at `/var/lib/vps-site-setup/sites/<domain>.meta`. Only managed sites get local deploys, workflow regeneration, and database info in the Panel.
_Avoid_: tracked site, registered site

**Site metadata**:
The key=value file describing a managed site (type, directories, service name, database credentials, GitHub repo). Single source of truth for the Panel, local deploys, and workflow regeneration.
_Avoid_: meta file, site record

**Deploy user**:
The `deploy` Linux account created by `setup`/`cicd`: owns site directories so `git pull` works, is a member of `www-data`, and is limited by a sudoers drop-in to exactly the commands the generated **Workflows** run.
_Avoid_: CI user, runner user

**Workflow**:
The per-site GitHub Actions deploy file generated at `/root/github-workflows/<domain>-deploy.yml`; the site repo copies it to `.github/workflows/deploy.yml`.
_Avoid_: pipeline, CI config

**Panel**:
The VPS Monitor web UI on port 9001 (`panel/app.py`): token-authed, shells out to the script for actions, and streams each action's log to the browser over SSE.
_Avoid_: dashboard, console

**Base stack**:
The packages `setup` installs once per VPS: Nginx, MariaDB, PostgreSQL, PHP 8.3-FPM + extensions, Composer, Node.js 24, Python 3, Certbot — plus the **Deploy user**.
_Avoid_: LAMP, dependencies

## Non-terms

Docker/DDEV containers (`vps-e2e`, `vps-docs-smoke`, `vps-test:local`) are the test rig, not part of the product's language — they live only in the development docs.
