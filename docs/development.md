# Development

## Docker test VPS

`.ddev/docker-compose.vps.yaml` defines a privileged Ubuntu 24.04 container (`ddev-${DDEV_SITENAME}-vps`, in practice `ddev-vps-setup-test-vps`) with real systemd, the repo mounted read-write at `/opt/repo`, and port 9001 published. The image is built from `.ddev/vps-test.Dockerfile`.

### a) With DDEV

```bash
ddev start
./ddev-vps.sh            # shells into the container
./ddev-vps.sh <cmd>      # run a command inside it
```

`ddev-vps.sh` sets `-it` only when stdin is a TTY, defaults to `bash` when given no arguments, and `exec`s `docker exec` against `ddev-vps-setup-test-vps`.

### b) Plain Docker (used for the verified smoke test)

Build the image first:

```bash
docker build -t vps-test:local -f .ddev/vps-test.Dockerfile .ddev
```

Then run a container mirroring the compose service:

```bash
docker run -d --name vps-test --privileged \
  -e container=docker \
  -v "$PWD":/opt/repo:cached \
  -v /sys/fs/cgroup:/sys/fs/cgroup:rw \
  -p 9001:9001 \
  vps-test:local
```

Shell in with `docker exec -it vps-test bash`. Stop/remove with `docker rm -f vps-test`.

## Working inside the container

```bash
cd /opt/repo
bash vps-site-setup.sh setup     # base stack
bash vps-site-setup.sh panel     # panel on :9001, prints URL + token
```

The repo is mounted read-write, so script edits are live. Wipe and retest:

```bash
docker rm -f vps-test
# re-run the docker run above
```

(With DDEV: `ddev stop && docker rm -f ddev-vps-setup-test-vps && ddev start`.)

Note: the minimal image ships without `sudo` — install it (`apt-get install -y sudo`) before `setup`. On this image `systemctl enable --now postgresql` can hang; start postgres manually (`pg_ctlcluster 16 main start`). These are container/systemd quirks, not script defects.

## Running the tests

On the host (bash 5.3) and inside the container (bash 5.2):

```bash
bash tests/vps_site_setup_test.sh
```

One-shot from the host against the image:

```bash
docker run --rm -v "$PWD":/host:ro vps-test:local bash /host/tests/vps_site_setup_test.sh
```

The three original sections pin: `ask_var` env-var precedence; `choose_site_type` stdout cleanliness; `DB_*` defaults under `set -u`. (The file also covers `resolve_site_domain` and the `site-add` no-domain error message.)

## Panel in the container

```bash
bash vps-site-setup.sh panel
```

Host URL: `http://localhost:9001`. The token is printed once.

## Repo map for contributors

- `vps-site-setup.sh` (~1349 lines) — sections: 1 base stack, 2 site types, 3 list sites, 4 local deploy, 5 CI/CD prep, 6 panel install, 7 menu.
- `panel/app.py` (~691 lines) — stdlib HTTP server, auth, probes, actions, GitHub mirror.
- `panel/static/` — `index.html`, `app.js`, `style.css`.
- `tests/vps_site_setup_test.sh` (78 lines).