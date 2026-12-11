# Feature map — fix-ask-var-noninteractive (P2)

Run envelope: `docs/automation/runs/fix-ask-var-noninteractive.md`.

## No user-facing UI surface

This change touches no UI, no routes, no visual output the end user sees in a browser (the `choose_site_type` menu still prints — to stderr, unchanged content). Attestation: the affected surface is the programmatic calling convention of `vps-site-setup.sh`.

## The "end user" here is the programmatic caller

1. **The panel** (`panel/app.py`, action `add_site`) builds env vars from `ENV_MAP` and runs `bash vps-site-setup.sh site-add` with `NONINTERACTIVE=1`. Every value flows through `ask_var` → bug 1 aborted every such run ("invalid indirect expansion"); now env vars win and fallbacks apply.
2. **Interactive + scripted callers** capture `type="$(choose_site_type)"` in `add_site` → bug 2 polluted the captured value with menu text; now stdout carries only the selection.
3. **`save_site_meta`** runs at the end of every `add_site` → bug 3 crashed under `set -u` when `SITE_DB=none`; now the DB_* globals default at script top.

## Walkthrough evidence

`tests/vps_site_setup_test.sh` exercises exactly these three caller patterns (env-var precedence; stdout-only capture; DB_* defaults present without provisioning) and passes on bash 5.3.8 and 5.2.21 — see proof record.

## Residual gaps (out of this run's scope)

- Full end-to-end `site-add` in a live container (nginx write, metadata files, workflow generation) — owned by the docs run's smoke-test ticket on wayfinder map #1.
