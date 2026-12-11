---
version: 5
updated_at: 2026-12-11T05:00:00Z
branch: agent-loop/vps-site-setup-docs-20261211-1002
goal: "Produce the VPS Site Setup documentation set per wayfinder map #1: README + docs/{getting-started,site-types,cicd,panel,architecture,development,troubleshooting}.md + GLOSSARY.md + docs/images/ screenshots, in English, every command verified against vps-site-setup.sh and smoke-tested in the test container, wayfinder tickets resolved, ending merge-ready."
acceptance_criteria:
  - "AC1: README.md exists with a one-paragraph pitch ('VPS Site Setup'), feature list, quick start, and links into docs/ — quick-start commands match the smoke-test ticket's verified sequence verbatim"
  - "AC2: docs/{getting-started,site-types,cicd,panel,architecture,development,troubleshooting}.md all exist; the site-type table matches choose_site_type/detect_repo_type exactly; every command and env var in the docs appears in vps-site-setup.sh or panel/app.py"
  - "AC3: GLOSSARY.md exists in the domain-modeling glossary format with the canonical terms (site type, managed site, deploy user, provisioning, panel, workflow)"
  - "AC4: docs/images/ contains the panel screenshots referenced by README.md and docs/panel.md"
  - "AC5: wayfinder tickets #2 (smoke-test) and #3 (screenshots) are resolved and closed with resolution comments, and map #1's Decisions-so-far links them"
  - "AC6: the isolated judge's verdict is pass"
scope:
  in:
    - "README.md (new)"
    - "docs/*.md (seven new files) + docs/images/* (screenshots)"
    - "GLOSSARY.md (new)"
    - "Resolving wayfinder map #1 tickets #2 and #3 (comment + close + map Decisions-so-far)"
    - "Run records under docs/automation/runs/"
  non_goals:
    - "Code changes beyond doc-link fixes"
    - "Doc translations"
    - "CONTRIBUTING.md, LICENSE, docs CI/linting"
    - "Renaming the repo"
changed_surface:
  - "README.md (new)"
  - "docs/getting-started.md, docs/site-types.md, docs/cicd.md, docs/panel.md, docs/architecture.md, docs/development.md, docs/troubleshooting.md (new)"
  - "docs/images/* (new)"
  - "GLOSSARY.md (new)"
  - "GitHub issues #1-#3 (labels/state/comments on the wayfinder map and its tickets)"
constraints_risks:
  - "Docs that lie are worse than no docs: the walkthrough is smoke-tested in the container before guides are written; commands match the verified sequence verbatim"
  - "Container volatility: the operator's vps-e2e container disappeared mid-run earlier today; rebuild from the vps-test:local image / .ddev compose when needed"
  - "Concurrent external activity observed twice today (unexpected commit on main, removed container): re-check git state before every commit; commit only this run's files"
  - "Panel reachability from the host (port 9001) is unproven — the screenshots step must discover the route or record why it fails"
artifact_bundle:
  diff: "branch agent-loop/vps-site-setup-docs-20261211-1002 vs main (new files only)"
  proof_record: "docs/automation/runs/vps-site-setup-docs-proof.md"
  feature_map: "docs/automation/runs/vps-site-setup-docs-feature-map.md"
  judge_verdict: "docs/automation/runs/vps-site-setup-docs-judge-verdict.md"
  gate_cards:
    - "docs/automation/runs/vps-site-setup-docs-merge-gate.md"
  correction_records:
    - "docs/automation/runs/vps-site-setup-docs-correction-1.md"
  revised_plan: null
gate_status:
  current_phase: done
  blocked: false
  reason: "pass: proof pass (AC1-AC5), judge round 2 pass (round 1 fail → correction-1 fixed both majors + minor), merge gate pending operator merge"
---

# Run: vps-site-setup-docs

## Goal

Produce the VPS Site Setup documentation set per [wayfinder map #1](https://github.com/giangvincent/vps-monitoring/issues/1): README + seven docs + `GLOSSARY.md` + panel screenshots, in English, commands verified against the script, ending merge-ready.

## Acceptance criteria (observable)

1. **AC1**: `README.md` — pitch ("VPS Site Setup"), features, quick start matching the smoke-test's verified sequence verbatim, docs links, a screenshot.
2. **AC2**: the seven docs exist; site-type table matches `choose_site_type`/`detect_repo_type` exactly; every documented command/env var exists in `vps-site-setup.sh` or `panel/app.py`.
3. **AC3**: `GLOSSARY.md` in the domain-modeling format with the canonical terms.
4. **AC4**: `docs/images/` screenshots referenced by README and `docs/panel.md`.
5. **AC5**: wayfinder tickets [#2](https://github.com/giangvincent/vps-monitoring/issues/2) and [#3](https://github.com/giangvincent/vps-monitoring/issues/3) resolved + closed; map #1 Decisions-so-far links them.
6. **AC6**: judge verdict pass.

## Scope / non-goals

In: the doc files, glossary, images, resolving map tickets #2/#3, run records. Non-goals: code changes beyond doc-link fixes, translations, CONTRIBUTING/LICENSE/docs CI, repo rename (map's out-of-scope list).

## Changed surface

README.md, docs/*.md (7), docs/images/*, GLOSSARY.md, GitHub issues #1–#3, run records.

## Constraints & risks

- Smoke-test before writing; docs match the verified sequence.
- Container volatility + concurrent external commits (observed twice today) — re-check git state before every commit.
- Panel host reachability on :9001 unproven — the screenshots step discovers the route or records why it fails.

## Draft plan

1. **Gate**: local file writes and local container work are reversible; one-way doors = pushing/merging (handled at the merge phase, manual) and closing GitHub tickets (reversible by reopening — reversible enough). No gate cards needed before merge.
2. **Build, in order** (map #1's dependency wiring):
   a. Resolve [smoke-test ticket #2](https://github.com/giangvincent/vps-monitoring/issues/2) — AFK subagent: bring up the test container from `.ddev/docker-compose.vps.yaml` (repo at `/opt/repo`, privileged, cgroup mount), run `setup`, then `site-add` for one simple site, verify nginx serves it, record the verified copy-pasteable sequence + gotchas + which CI/CD parts are not verifiable in-container; comment + close the ticket; leave the container running with the panel installed for the screenshots step.
   b. Resolve [screenshots ticket #3](https://github.com/giangvincent/vps-monitoring/issues/2 sibling #3) — capture overview/sites/action-streaming screenshots into `docs/images/` via browser; comment + close.
   c. Write the seven docs + README + GLOSSARY (vocabulary-first), using the verified sequence and the script/panel source as ground truth.
   d. Wayfinder map bookkeeping: Decisions-so-far entries for #2/#3 (+ #4/#5/#6 as their content lands), fog graduation per the map.
3. **Prove (P1+P2)**: AC-by-AC check (files exist; every documented command greps back to the script; site-type table diffed against source; images referenced; tickets closed); feature map = the docs user journey (new-user walkthrough simulation).
4. **Merge (P4)**: gate card → merge-ready; you merge manually.
5. **Review (P3)**: isolated judge on the artifact bundle.

## Approval record

Approved by human: giangvincent — 2026-12-11T03:04:27Z — "Approve the vps-site-setup-docs draft plan recorded in docs/automation/runs/vps-site-setup-docs.md, so the loop may enter build (container smoke-test, ticket resolution, doc writing)."

## Monitor

- URL: http://localhost:4174
- PID: 73808 (`kill 73808` to stop)
- Envelope: /Users/giangvincent/Documents/personal/Vps Monitoring/docs/automation/runs/vps-site-setup-docs.md
