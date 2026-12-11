# Revised-plan proposal — fix-ask-var-noninteractive (self-improvement, P5)

Trigger: judge verdict `pass` with two minor findings (see `fix-ask-var-noninteractive-judge-verdict.md`). No correction records; proof passed first time.

## Proposed plan updates (for human approval — one-way door, gated)

1. **Test hardening (minor 2)**: when `tests/vps_site_setup_test.sh` is next touched, assert the menu text still appears on stderr (`choose_site_type 2>&1 >/dev/null | grep -q "Choose application type"`) so the relocation is pinned, not just the stdout cleanliness. Trivial, no behavior change.
2. **Container-level `add_site` smoke (minor 1)**: already owned by the docs run's smoke-test ticket on [wayfinder map #1](https://github.com/giangvincent/vps-monitoring/issues/2) — no new ticket, no plan change here; this run simply hands the residual to that ticket.

## Gate card

- **Action**: apply revised plan (items above) to the next relevant run.
- **Blast radius**: test file only (item 1); none for item 2.
- **Rollback/undo**: revert the test line.
- **Approval state**: **pending**

## Effect on this run

None — this run ends at Done with the proposal left for human approval (pass-with-minor-findings does not block Done).
