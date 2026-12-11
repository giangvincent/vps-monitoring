# Proof record — vps-site-setup-docs (P1)

Run envelope: `docs/automation/runs/vps-site-setup-docs.md`. Branch: `agent-loop/vps-site-setup-docs-20261211-1002`.

## AC-by-AC evidence

| AC | Check | Evidence |
|----|-------|----------|
| AC1 | README exists; pitch ("VPS Site Setup"), feature list, quick start, docs links | `README.md` written; quick start = ticket #2's verified sequence verbatim (setup → env-var site-add → certbot → panel); screenshot referenced |
| AC2 | Seven docs exist; site-type menu quoted exactly; documented commands trace to source | Files present (`ls` in proof run); menu wording diffed against `choose_site_type` during proof — but that diff itself was wrong (see corrections below); command trace greps: mariadb-secure-installation, ufw allow, certbot --nginx, SITE_PYTHON_EXEC, VPS_SSH_KEY, fastcgi-php.conf all present in source + docs |
| AC3 | GLOSSARY.md in domain-modeling format | Written: Site type, Provisioning, Managed site, Site metadata, Deploy user, Workflow, Panel, Base stack + non-terms note |
| AC4 | docs/images/ screenshots referenced by README + panel.md | 5 PNGs present (login, overview, sites, action success, action failure); README references 1, panel.md 6, troubleshooting.md 1 |
| AC5 | Tickets #2 #3 (and #4 #5 #6) resolved + closed; map links them | `gh issue list --state closed` shows #2 and #3 closed with resolution comments; #4 #5 #6 closed likewise; map #1 body carried Decisions-so-far links to all five — but #3–#6 were misplaced after "## Out of scope" at proof time (fixed in correction round 1) |
| AC6 | Judge verdict | See `vps-site-setup-docs-judge-verdict.md` (review phase) |

## Proof-run corrections (self-caught, fixed before review)

1. Screenshots had landed in the Playwright MCP sandbox root, not the repo — located by path and copied into `docs/images/`.
2. troubleshooting.md lacked the action-log screenshot reference promised in ticket #3's resolution — added.

## Corrections after judge round 1 (P5 — see correction-1 record)

1. The type-4 menu quote in site-types.md was restored to the committed source's exact wording ("Vite frontend + Node.js backend in same project (SPA + API)") — the proof-run "correction" had itself introduced a misquote by editing from stale source knowledge. Caught by judge finding 1.
2. The map's #3–#6 decision entries were relocated from after "## Out of scope" to under "## Decisions so far" (they had been appended at file end). Caught by judge finding 2.

## Not-verifiable boundary (recorded, from ticket #2)

Real GitHub secrets/runner SSH, real DNS/HTTPS issuance, actual repo deploys, and the panel's PAT mirror (#8 makes it non-functional regardless) are not exercisable in the disposable container. The docs state this boundary explicitly (cicd.md, panel.md).

## Verdict

**pass** (pending judge confirmation).
