# Gate card — merge — vps-site-setup-docs (P4)

- **Action**: `merge agent-loop/vps-site-setup-docs-20261211-1002 → main` (branch or PR; the operator performs it — the loop never merges or pushes).
- **Blast radius**: new files only — `README.md`, `GLOSSARY.md`, `docs/*.md` (7), `docs/images/*.png` (5), `docs/automation/runs/vps-site-setup-docs*.md`; no existing file modified on this branch; GitHub issues #2–#6 closed (reversible by reopening).
- **Rollback/undo**: `git revert` the merge commit; docs are additive — no data, config, or code at risk.
- **Approval state**: **pending** → fill after operator decision (approved = operator merges manually; the card then reads approved).

## Merge-ready state

Checks pass = Prove pass (proof record) + no pending one-way-door gate + this card's approval recorded. Wayfinder map #1: all five tickets closed, map body updated — the docs destination is met on merge.

**Ready to merge / PR guidance**: merge the branch to `main` (or open a PR from it). The fix run's branch `agent-loop/fix-ask-var-noninteractive-20261211-0954` merges independently (run records only).
