# Proof record — fix-ask-var-noninteractive (P1)

Run envelope: `docs/automation/runs/fix-ask-var-noninteractive.md` (version 3 at proof time).
Candidate change: commit `019d229` (diff range `e384fd3..019d229`).

## Verification commands and results

| # | Check | Environment | Command | Result |
|---|-------|-------------|---------|--------|
| 1 | AC1+AC2 regression test | macOS, bash 5.3.8 (local) | `bash tests/vps_site_setup_test.sh` | `ok: vps-site-setup` — exit 0 |
| 2 | Syntax | macOS, bash 5.3.8 | `bash -n vps-site-setup.sh` | ok, exit 0 |
| 3 | AC1+AC2 regression test | Ubuntu 24.04, bash 5.2.21 (docker image `vps-test:local`, one-shot container, repo mounted read-only) | `docker run --rm -v "$PWD":/host:ro vps-test:local bash -c '... bash /host/tests/vps_site_setup_test.sh'` | `ok: vps-site-setup` — exit 0 |
| 4 | AC3 changed-surface confinement | git | `git diff e384fd3..019d229 -- vps-site-setup.sh` | +15 −9, exactly three hunks: DB_* defaults block; `ask_var` val on its own `local`; `choose_site_type` menu to stderr |

## What the test covers (maps to the three bugs)

1. `ask_var` env-var precedence: env var wins; unset and empty env var fall back to default — no "invalid indirect expansion" abort.
2. `choose_site_type` stdout cleanliness: `SITE_TYPE=3` + menu on stderr → captured value is exactly `3`.
3. `DB_*` defaults exist without `provision_db`: `DB_ENGINE == none`, `DB_NAME`/`DB_USER`/`DB_PASS` defined — `save_site_meta` no longer crashes under `set -u` with `SITE_DB=none`.

## Notes / deviations during proof

- The operator's `vps-e2e` container (up at investigation time) was removed by external activity before the container-leg ran. Replaced by an equivalent one-shot run of the same image (`vps-test:local`) with a read-only repo mount — disposable, no state touched, same bash 5.2.21.
- No correction records needed: first-pass pass on all ACs.

## Verdict

**pass** — AC1, AC2, AC3 all observable and green on both bash versions.
