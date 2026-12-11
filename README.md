# VPS Site Setup

Turn a bare Ubuntu 24.04 VPS into a managed web server with one script: base stack (Nginx, MariaDB, PostgreSQL, PHP 8.3-FPM, Composer, Node 24, Python 3, Certbot), six site types provisioned end-to-end (Nginx config, systemd units, per-site databases), generated GitHub Actions deploy workflows, and a token-authed web panel that streams every action's log live.

![VPS Monitor panel — Overview](docs/images/panel-overview.png)

## Quick start

On a fresh Ubuntu 24.04 VPS (full walkthrough: [docs/getting-started.md](docs/getting-started.md)):

```bash
sudo bash vps-site-setup.sh setup          # base stack + deploy user + deploy key
sudo SITE_DOMAIN=example.com SITE_TYPE=3 SITE_DB=none bash vps-site-setup.sh site-add
sudo certbot --nginx -d example.com        # after DNS points at the VPS
sudo bash vps-site-setup.sh panel          # optional web panel on :9001
```

`site-add` is interactive without env vars; the env-var form above is what the panel and CI use. Then verify: `curl -I http://example.com`.

## Features

- **Site types** 1–6 + `auto`-detect from a cloned repo — [docs/site-types.md](docs/site-types.md)
- Non-interactive provisioning driven by `SITE_*` env vars (the panel's language)
- Per-site MariaDB/PostgreSQL provisioning with credentials printed once
- Generated GitHub Actions **Workflow** per site + one-command CI/CD prep (deploy user, sudoers, secrets checklist) — [docs/cicd.md](docs/cicd.md)
- **VPS Monitor panel**: token auth, live log streaming over SSE, site probes, stack detection — [docs/panel.md](docs/panel.md)
- Disposable Docker test rig with real systemd — [docs/development.md](docs/development.md)

## Documentation

| Doc | What it covers |
|---|---|
| [docs/getting-started.md](docs/getting-started.md) | Fresh VPS → deployed site walkthrough |
| [docs/site-types.md](docs/site-types.md) | The six types, env vars, auto-detection |
| [docs/cicd.md](docs/cicd.md) | Deploy user, sudoers, workflows, GitHub secrets |
| [docs/panel.md](docs/panel.md) | Panel install, tabs, actions, security |
| [docs/architecture.md](docs/architecture.md) | How script, metadata, Nginx, panel fit together |
| [docs/development.md](docs/development.md) | Test rig, running the script in a container, tests |
| [docs/troubleshooting.md](docs/troubleshooting.md) | Known failures, logs, probes, recovery |
| [GLOSSARY.md](GLOSSARY.md) | Canonical terms used across the docs |

## Known issues

- PHP site types (1, 5) fail `nginx -t` on stock Ubuntu 24.04 — [#7](https://github.com/giangvincent/vps-monitoring/issues/7)
- Panel GitHub Actions mirror endpoints crash with a `NameError` — [#8](https://github.com/giangvincent/vps-monitoring/issues/8)

## Requirements

Ubuntu 24.04, root (sudo). The panel is Python 3 stdlib only — no pip installs.
