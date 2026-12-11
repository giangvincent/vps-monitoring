# Judge verdict — vps-site-setup-docs (round 1)

**Verdict**: fail

**Findings**:
- (major) `docs/site-types.md` menu block quotes type 4 as "Vite + Node.js backend in same project (SPA + API)" but `choose_site_type` in `vps-site-setup.sh` prints "Vite frontend + Node.js backend in same project (SPA + API)" — violates AC2's "quoted exactly" requirement (proof record's claimed correction is not actually applied).
- (major) feature map #1 (`docs/automation/runs/vps-site-setup-docs-feature-map.md`) links only ticket #2 under "Decisions so far"; tickets #3–#6 are listed after "Out of scope" instead, so AC5's requirement that #2 and #3 be linked under that heading is not met.
- (minor) proof record overstates verification (claims menu quote corrected and map links all five tickets), so it cannot be relied on as evidence.

**Notes**: All 7 docs, README, GLOSSARY, and 5 PNGs exist and are committed; tickets #2 and #3 are CLOSED with resolution comments. Commands/env vars checked against source trace correctly. Uncommitted WIP in `vps-site-setup.sh`/tests is out of scope per task. Fix the two wording/placement items and re-run judge to reach merge-ready.

---
*Round 1, produced by an isolated P3 judge subagent consuming the artifact bundle only. Corrections applied in correction-1; round 2 verdict follows below.*
