# Feature map — vps-site-setup-docs (P2)

Run envelope: `docs/automation/runs/vps-site-setup-docs.md`.

## End-user journey simulated

The docs' "end user" is a person with a bare Ubuntu 24.04 VPS. The walkthrough evidence chain:

1. **Real execution**: ticket #2's smoke-test ran the actual journey in a disposable container (setup → env-var site-add → nginx serving verified → panel install + token login verified over HTTP). The resolution comment holds the verified sequence the docs reuse verbatim.
2. **Real UI**: ticket #3 captured the actual panel UI from a browser (login gate, overview, sites, provisioning action success + failure) — the same screens the docs describe.
3. **Docs claim → source trace**: every command/path/env var in the docs was grepped back to `vps-site-setup.sh` / `panel/app.py` during the proof run; the one drift found was corrected before review.

## User-facing surfaces covered

- New-user journey: getting-started.md (CLI), panel.md (GUI with screenshots).
- Contributor journey: development.md (test rig, both invocation paths), architecture.md.
- Failure journeys: troubleshooting.md (bug #7, lockout, DNS, firewall), with the failure-surface screenshot.

## Known-issue honesty

Two product bugs discovered during this run are documented, not hidden: #7 (PHP types fail nginx -t — found by provisioning a PHP site from the panel during screenshot capture) and #8 (gh_cache NameError — found by source review). Both are linked from README.md, site-types.md/panel.md, and troubleshooting.md/panel.md respectively.

## Residual gaps

- No visual walkthrough of a REAL deployment (real DNS/HTTPS/runner) — impossible in-container, stated in the docs.
- The panel-action-log screenshot shows a failure (#7) rather than a success for PHP types — accurate to current reality.
