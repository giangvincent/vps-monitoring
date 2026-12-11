# Correction record 1 — vps-site-setup-docs (P5)

Trigger: judge round 1 verdict **fail** (two major findings). Retry 1 of 3.

## Findings → fixes (deterministic, not prompt-only)

1. **Menu misquote (major)**: `docs/site-types.md` quoted the type-4 line as "Vite + Node.js backend in same project (SPA + API)" while committed `choose_site_type` (HEAD line 567) prints "Vite **frontend** + Node.js backend in same project (SPA + API)". The proof-run edit had introduced the drift by "correcting" from stale source knowledge.
   **Fix**: restored the exact source wording in the quoted menu block and the Type 4 heading.
   **Deterministic check**: `diff <(git show HEAD:vps-site-setup.sh | sed -n '564,570p' | sed 's/ *>&2$//' | sed 's/^  printf .//;s/.\\n.$//') <(sed -n '6,12p' docs/site-types.md)` → empty (all 7 lines identical). Applied post-fix: verified below.
2. **Map entry placement (major)**: tickets #3–#6 decision entries sat after "## Out of scope" on map #1 (appended at file end by the resolution step) instead of under "## Decisions so far".
   **Fix**: rebuilt the map body — the four entries relocated under "## Decisions so far", directly after the #2 entry; verified section order Destination → Notes → Decisions so far (5 entries) → Not yet specified → Out of scope.
3. **Proof-record overstatement (minor)**: proof record claimed the menu correction and the all-five-links placement as verified facts. Both rows and the corrections section were rewritten to reflect what was actually true at proof time and what the judge caught.

## Deterministic re-checks (post-fix, run in the correction cycle)

- Menu quote: all 7 lines of site-types.md's block are byte-identical to `choose_site_type`'s printed lines (source lines 564–570, minus the `>&2` redirect and printf scaffolding).
- Map: `gh issue view 1` — the only `## ` headings are the five template sections in order; all five `- [...]` decision links sit between "## Decisions so far" and "## Not yet specified".
- No other doc text changed in this correction round.
