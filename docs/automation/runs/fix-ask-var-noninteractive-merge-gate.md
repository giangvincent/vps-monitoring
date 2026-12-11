# Gate card — merge — fix-ask-var-noninteractive (P4)

- **Action**: no merge. The candidate change is already on `main` as commit `019d229`, landed by external activity before this run's branch policy applied. Operator amended the run to verify it as-is (envelope approval record, second line).
- **Blast radius**: `vps-site-setup.sh` (three hunks: DB_* defaults, `ask_var`, `choose_site_type`), `tests/vps_site_setup_test.sh` (new). Commit also bundles `AGENTS.md` + `docs/agents/*` (docs-effort artifacts; recorded as deviation, not part of this fix's surface).
- **Rollback/undo**: `git revert 019d229` on `main` — single revert commit, no history rewrite. (Force-push/branch-reset would itself be a one-way door; not the default.)
- **Approval state**: **approved** — operator selected "Amend envelope + continue" with merge phase recording "already on main".

## Merge-ready state

Checks pass = Prove pass (see proof record) + no pending one-way-door gate + approval recorded. The branch `agent-loop/fix-ask-var-noninteractive-20261211-0954` differs from `main` only by the run-record files under `docs/automation/runs/` — merging it is a fast-forward that lands the run records; the code change needs nothing.

**Ready to merge / PR guidance**: merge `agent-loop/fix-ask-var-noninteractive-20261211-0954` → `main` to land the run records (fast-forward; the code change is already there). The loop does not execute the merge and does not push.
