# Journey run in progress — handover

Build `24e07a58bbc06ef7e78c565a6a679bf8307baf3f`, isolated seeded database, headless Chromium, desktop 1280×800 and mobile 375×812 where recorded. **36 of 45 journeys have been attempted and scored; scores include partial coverage and are not 36 passes. Nine remain pending.** See each journey report and `run.json` for exact coverage, scores, caveats, and issue links. Do not interpret these results as an overall UX grade.

Completed recording: J-MGR-01–12, J-RES-01–10, J-ACC-01–10, and J-AUD-01, 03, 04, 06. Some paths were only partly tested; for example, accountant contact grant and cross-site isolation, auditor cross-site access, and imported bank-line provenance were not verified.

Pending: J-AUD-02, J-AUD-05, J-SAAS-01–06, and J-CHAIN-01. AUD-02 was started on F2: an existing owner was assigned the auditor role through the manager UI and the auditor's fiscal-year screen showed the signature locked until year-end close; no result has been recorded. Continue using the F2 seed, then perform the remaining journeys. A separate year-close attempt was blocked by #2322; do not assume this means the F2 scenario has been fully tested. The chain requires one new site and successive role handoffs; record blocked stages accurately, without fabricating state.

Filed defects: #2320 stale capital reserve balance; #2321 raw `CAPTURED` status in the local payment sandbox; #2322 year-close action absent under observed conditions; #2323 English internal correction error; #2324 stale auditor closed-period list; #2326 local test Google chooser exceeds mobile width; #2327 silent resident role redirects. Per-journey summaries were posted on the relevant role issues #1440–#1443. No application fixes were made.

Resume: read `.agents/rules/agentic-journey-testing.md` and the journey catalogue. Use the isolated stack and seed tools described in the rule. Report each journey, search existing issues before filing defects, post summaries to the relevant role issue, and continue past blockers. On this machine the working copy and artifacts are in `/tmp/sitepulse-journey-current`, run directory `apps/development-time/SitePulse/docs/testing/po-journeys/runs/2027-01-02-24e07a58/`; the currently seeded F2 manifest is `/tmp/sitepulse-audit-f2.json`. The temporary stack uses API port 8187 and web port 9187. Temporary infrastructure may need restarting; use fresh isolated data, not a shared database. Do not include test credentials in reports.

When all journeys are attempted, update this summary and ambiguities, render and lint the catalogue, and distinguish completed, partial, blocked and untested paths. Some recorded experience scores are broad estimates; per-journey reports carry the evidence and limitations.

## Journey management recommendation

The separate planning agent recommends keeping the versioned `catalogue/<role>.json` and generated `JOURNEY_PLAN.md` as the authoritative journey plan, immutable run records and evidence as the execution history, and GitHub issues for defects. A future strategy change can replace role-issue progress posts with a run dashboard, map catalogue IDs to runner charters, and check drift. That policy change was not made in this testing run.
