# Judge verdict — fix-ask-var-noninteractive

**Verdict**: pass

**Findings**:
- (minor) The regression test verifies DB_* definedness but cannot exercise the full `add_site`/`SITE_DB=none` → `save_site_meta` path (needs root/nginx); the crash fix is therefore validated by precondition, which matches AC2's stated scope.
- (minor) The `choose_site_type` check suppresses stderr, so it proves the menu is absent from stdout but not that its text is unchanged on stderr; the relocation itself is confirmed by the diff.

**Notes**:
- `bash tests/vps_site_setup_test.sh` prints `ok: vps-site-setup` with exit 0; `bash -n` passes.
- `git diff e384fd3..019d229 -- vps-site-setup.sh` shows exactly the three intended hunks; no other callers of `ask_var`/`choose_site_type`/`DB_*` are affected.
- Residual end-to-end `site-add` smoke test is already recorded as out of scope in the feature map.

---
*Produced by an isolated P3 judge subagent consuming the artifact bundle only (goal, ACs, diff `e384fd3..019d229`, proof record, feature map, merge gate card). Builder rationale excluded.*
