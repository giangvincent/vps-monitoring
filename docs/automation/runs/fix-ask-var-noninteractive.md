---
version: 1
updated_at: 2026-12-11T00:00:00Z
branch: agent-loop/fix-ask-var-noninteractive
goal: "Make ask_var and choose_site_type correct for programmatically-driven runs: env-var precedence works (no invalid indirect expansion), and choose_site_type keeps stdout clean (menu on stderr) so command substitution captures only the selection."
acceptance_criteria:
  - "AC1: bash tests/ask_var_test.sh prints 'ok: ask_var' (env var wins; unset and empty env var fall back to default)"
  - "AC2: sourcing the script and running t=$(choose_site_type) with stdin '1' captures only '1'; menu text appears on stderr, stdout carries just the selection"
  - "AC3: git diff shows changes confined to ask_var and choose_site_type in vps-site-setup.sh, plus the new tests/ask_var_test.sh"
scope:
  in:
    - "vps-site-setup.sh: ask_var indirect-expansion fix (val on its own local statement)"
    - "vps-site-setup.sh: choose_site_type menu output moved to stderr"
    - "tests/ask_var_test.sh (new regression test)"
  non_goals:
    - "Docs effort (README/guides) — separate agent-loop run on wayfinder map #1"
    - "CI wiring for tests"
    - "Container-level end-to-end site-add proof — belongs to the docs run's smoke-test ticket"
    - "Refactors beyond the two named functions"
changed_surface:
  - "vps-site-setup.sh (ask_var, choose_site_type)"
  - "tests/ask_var_test.sh (new file)"
constraints_risks:
  - "bash semantics: a single local statement expands every RHS before performing any assignment; the fix keeps val=\"${!name:-}\" on its own local line"
  - "bash version drift: local machine runs 5.3, Ubuntu 24.04 runs 5.2 — the regression test must pass on both; verify in vps-e2e when reachable"
  - "untracked AGENTS.md and docs/ sit in the tree; the build commit must add only the fix and the test"
artifact_bundle:
  diff: null
  proof_record: null
  feature_map: null
  judge_verdict: null
  gate_cards: []
  correction_records: []
  revised_plan: null
gate_status:
  current_phase: plan
  blocked: true
  reason: "hard gate: human approval missing"
---

# Run: fix-ask-var-noninteractive

## Goal

Make `ask_var` and `choose_site_type` correct for programmatically-driven runs.

- Bug: `local name="$1" prompt="$2" default="${3:-}" val="${!name:-}"` — bash expands every RHS of a single `local` before performing any of its assignments, so `${!name:-}` was expanded before `name` was assigned. Result: "name: invalid indirect expansion" abort — any env-var-driven `ask_var` call (the panel's `site-add`, every `NONINTERACTIVE=1` flow) broke.
- Fix 1: `val` gets its own `local` statement.
- Fix 2: `choose_site_type` prints its menu to stderr so `type=$(choose_site_type)` captures only the selection.

## Acceptance criteria (observable)

1. **AC1**: `bash tests/ask_var_test.sh` prints `ok: ask_var` — env var wins; unset and empty env var fall back to default.
2. **AC2**: source the script, run `t=$(choose_site_type <<< "1")` — `$t` is exactly `1`; menu text goes to stderr.
3. **AC3**: `git diff` confined to `ask_var`/`choose_site_type` in `vps-site-setup.sh` plus the new `tests/ask_var_test.sh`.

## Scope / non-goals

In: the two function fixes + the regression test. Non-goals: docs (separate run on map #1), CI wiring, container-level end-to-end `site-add` proof (docs run's smoke-test ticket), refactors beyond the two functions.

## Changed surface

`vps-site-setup.sh` (`ask_var`, `choose_site_type`), `tests/ask_var_test.sh` (new).

## Constraints & risks

- The bash `local`-expansion trap is version-stable across 5.2/5.3; the test pins it.
- Untracked `AGENTS.md` and `docs/` in tree — build commit adds only the fix + test.

## Draft plan

1. **Gate**: actions here are reversible (local file edits, local container exec, branch creation) — no one-way doors before merge; merge gets its own gate card.
2. **Build**: create feature branch `agent-loop/fix-ask-var-noninteractive-<ts>` from `main`; commit the existing uncommitted fix + test (only `vps-site-setup.sh` and `tests/ask_var_test.sh`).
3. **Prove (P1+P2)**: run `bash tests/ask_var_test.sh` locally; run the same test inside `vps-e2e` (bash 5.2, disposable container — copy both files in, no state touched); sourced `choose_site_type` stdout-cleanliness check; record proof record + feature-map attestation (no user-facing UI surface; the "user" is the panel/CLI calling these functions).
4. **Merge (P4)**: gate card → merge-ready; you merge manually.
5. **Review (P3)**: isolated judge subagent consumes only the artifact bundle.

## Approval record

<!-- not approved yet -->
