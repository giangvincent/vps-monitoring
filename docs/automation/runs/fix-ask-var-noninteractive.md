---
version: 5
updated_at: 2026-12-11T03:20:00Z
branch: agent-loop/fix-ask-var-noninteractive-20261211-0954
goal: "Make vps-site-setup.sh correct for programmatically-driven runs: ask_var env-var precedence works (no invalid indirect expansion), choose_site_type keeps stdout clean (menu on stderr), and save_site_meta cannot crash on unbound DB_* variables when SITE_DB=none."
acceptance_criteria:
  - "AC1: bash tests/vps_site_setup_test.sh prints 'ok: vps-site-setup' (ask_var env var wins; unset and empty fall back to default)"
  - "AC2: the same test also proves choose_site_type prints only the selection to stdout (menu on stderr) and DB_ENGINE defaults to 'none' with DB_NAME/DB_USER/DB_PASS defined"
  - "AC3: the candidate change in vps-site-setup.sh is confined to (a) DB_* global defaults, (b) ask_var val on its own local statement, (c) choose_site_type menu to stderr — verified by git diff e384fd3..019d229 -- vps-site-setup.sh; plus the new tests/vps_site_setup_test.sh"
scope:
  in:
    - "vps-site-setup.sh: DB_* global defaults (unbound-variable crash when SITE_DB=none)"
    - "vps-site-setup.sh: ask_var indirect-expansion fix (val on its own local statement)"
    - "vps-site-setup.sh: choose_site_type menu output moved to stderr"
    - "tests/vps_site_setup_test.sh (new regression test covering all three)"
  non_goals:
    - "Docs effort (README/guides) — separate agent-loop run on wayfinder map #1"
    - "CI wiring for tests"
    - "Container-level end-to-end site-add proof — belongs to the docs run's smoke-test ticket"
    - "Refactors beyond the three named changes"
changed_surface:
  - "vps-site-setup.sh (DB_* defaults block, ask_var, choose_site_type)"
  - "tests/vps_site_setup_test.sh (new file)"
constraints_risks:
  - "bash semantics: a single local statement expands every RHS before performing any assignment; the fix keeps val=\"${!name:-}\" on its own local line"
  - "bash version drift: local machine runs 5.3, Ubuntu 24.04 runs 5.2 — the regression test must pass on both; verify in vps-e2e"
  - "DEVIATION (recorded): the candidate change was committed externally to main as 019d229 before this run's branch policy applied; the commit also bundles AGENTS.md and docs/agents/* (docs-effort artifacts, not part of this fix's changed surface); the test file was renamed from tests/ask_var_test.sh to tests/vps_site_setup_test.sh and extended"
artifact_bundle:
  diff: "git diff e384fd3..019d229"
  proof_record: "docs/automation/runs/fix-ask-var-noninteractive-proof.md"
  feature_map: "docs/automation/runs/fix-ask-var-noninteractive-feature-map.md"
  judge_verdict: "docs/automation/runs/fix-ask-var-noninteractive-judge-verdict.md"
  gate_cards:
    - "docs/automation/runs/fix-ask-var-noninteractive-merge-gate.md"
  correction_records: []
  revised_plan: "docs/automation/runs/fix-ask-var-noninteractive-revised-plan.md"
gate_status:
  current_phase: done
  blocked: false
  reason: "pass: proof pass (AC1-AC3, bash 5.3 + 5.2), judge pass (2 minor findings), merge gate approved (already on main as 019d229)"
---

# Run: fix-ask-var-noninteractive

## Goal

Make `vps-site-setup.sh` correct for programmatically-driven runs.

- Bug 1: `local name="$1" prompt="$2" default="${3:-}" val="${!name:-}"` — bash expands every RHS of a single `local` before performing any of its assignments, so `${!name:-}` was expanded before `name` was assigned. Result: "name: invalid indirect expansion" abort — any env-var-driven `ask_var` call (the panel's `site-add`, every `NONINTERACTIVE=1` flow) broke.
- Bug 2: `choose_site_type` printed its menu to stdout, so `type=$(choose_site_type)` captured menu text along with the selection.
- Bug 3 (surfaced after Bug 1's fix made non-interactive flows progress further): `save_site_meta` read `DB_ENGINE`/`DB_NAME`/`DB_USER`/`DB_PASS` which only `provision_db` set — under `set -u`, `site-add` with `SITE_DB=none` crashed with "DB_ENGINE: unbound variable".

## Acceptance criteria (observable)

1. **AC1**: `bash tests/vps_site_setup_test.sh` prints `ok: vps-site-setup` — env var wins; unset and empty env var fall back to default.
2. **AC2**: the same test proves `choose_site_type` prints only the selection to stdout (menu on stderr) and `DB_ENGINE` defaults to `none` with `DB_NAME`/`DB_USER`/`DB_PASS` defined.
3. **AC3**: `git diff e384fd3..019d229 -- vps-site-setup.sh` shows changes confined to the DB_* defaults block, `ask_var`, and `choose_site_type`; plus the new `tests/vps_site_setup_test.sh`.

## Scope / non-goals

In: the three fixes + the regression test. Non-goals: docs (separate run on map #1), CI wiring, container-level end-to-end `site-add` proof (docs run's smoke-test ticket), refactors beyond the three changes.

## Changed surface

`vps-site-setup.sh` (DB_* defaults, `ask_var`, `choose_site_type`), `tests/vps_site_setup_test.sh` (new).

## Constraints & risks

- The bash `local`-expansion trap is version-stable across 5.2/5.3; the test pins it.
- **Deviations (recorded, operator-approved)**: the candidate change was committed externally to `main` as `019d229` before branch policy applied (branch `agent-loop/fix-ask-var-noninteractive-20261211-0954` inherits it; merge phase becomes a no-op); the commit bundles `AGENTS.md` + `docs/agents/*` (docs-effort artifacts, outside this fix's changed surface); the test file was renamed from `tests/ask_var_test.sh` to `tests/vps_site_setup_test.sh` and extended.

## Draft plan

1. **Gate**: actions here are reversible (local file edits, local container exec) — no one-way doors; the merge phase records "already on main" per the operator's amend decision.
2. **Build**: no-op — candidate change already exists as commit `019d229` on `main` (operator-approved deviation).
3. **Prove (P1+P2)**: run `bash tests/vps_site_setup_test.sh` locally (bash 5.3) and inside `vps-e2e` (bash 5.2, disposable container — copy both files in, no state touched); record proof record + feature map (the "end user" is the programmatic caller — the panel's `site-add` — and the test exercises exactly that call pattern).
4. **Merge (P4)**: gate card recording "already on main as 019d229"; run marked merge-ready; operator lands the run-record files by merging this branch (fast-forward) if desired.
5. **Review (P3)**: isolated judge subagent consumes only the artifact bundle.

## Approval record

Approved by human: giangvincent — 2026-12-11T02:54:20Z — "Approve the fix-ask-var-noninteractive draft plan recorded in docs/automation/runs/fix-ask-var-noninteractive.md, so the loop may enter build."

Approved by human: giangvincent — 2026-12-11T02:58:00Z — "Amend the fix-ask-var-noninteractive run to verify commit 019d229 as-is (three fixes + rewritten test, already on main) and continue to prove/judge; merge phase records 'already on main'."

## Monitor

- URL: http://localhost:4173
- PID: 42327 (`kill 42327` to stop)
- Envelope: /Users/giangvincent/Documents/personal/Vps Monitoring/docs/automation/runs/fix-ask-var-noninteractive.md
