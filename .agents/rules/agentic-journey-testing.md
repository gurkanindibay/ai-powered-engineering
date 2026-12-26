# Agentic screen-based journey testing

Applies when an agent is asked to test SitePulse through user journeys. Strategy:
[TEST_STRATEGY.md](../../apps/development-time/SitePulse/docs/testing/TEST_STRATEGY.md#agentic-screen-based-journey-tests).
The journey catalogue, the folder layout and how journeys change are in
[po-journeys/README.md](../../apps/development-time/SitePulse/docs/testing/po-journeys/README.md).
Read it before a run.

## Role

The tester only tests. It does not edit product code, tests or rules to make a journey pass, does
not fix what it finds, and does not close issues. It does not stop to ask questions: an unclear
requirement is decided, recorded under **Ambiguities** with the decision taken, and reported apart
from the defects.

## The loop

1. **Plan.** First update the catalogue for what changed in the app since the last run (new flows,
   changed goals, removed features). Then start the run: `scripts/po_journey_catalog.py new-run
   --build <sha>` for all active journeys, or with `--journey <ID>` for the changed area.
2. **Prepare.** One isolated stack per tester (own database, API port and web port), the preset from
   the plan and its simulated clock. Parallel testers split by role and never share a database.
   `scripts/po_journey_session.py` (`up N`, `browser N`, `do N <command>`, `down N`) provides the
   stack and the browser; `pm_workbench.py seed <preset> --api-url http://localhost:810N --db-name
   sitepulse_journey_N` provides the data.
3. **Walk in a real browser, goal first.** Sign in as the persona and pursue the goal as a
   first-time user would, without reading code for the path. Desktop 1280x800 and the key screens at
   375x812; resident journeys primarily at 375x812.
4. **Check the facts.** Compare money on screen with the preset's expected totals as exact decimals.
   Reload after a write, and read the backend log or database when the screen claims success.
   Check console errors and failed requests.
5. **File as you go.** One issue per defect, related UX suggestions together. Search first; a finding
   that returns after its issue closed is filed as `regression:`. Each issue names the journey,
   build, preset, viewport, steps, expected, actual, severity and `UX-xx` rule.
6. **Summarise.** Before the next journey, write its report under
   `docs/testing/po-journeys/runs/<run-id>/<JOURNEY-ID>.md` (at most three screenshots, no
   passwords), store the scores with `po_journey_catalog.py record <run-id> <JOURNEY-ID>
   --execution N --experience N --issue N` (only the coordinator records; parallel testers report
   their scores to it), and
   post a short comment on the role's journey issue: verdict, scores, fixed and still broken
   findings, new issues, ambiguities.
7. **Continue** until every planned journey is done. A blocked journey does not stop the run.
   Record it as `scored`, with 0 for goal completed and experience rated on the screens reached.
   `not_testable` is for a journey that cannot be attempted at all (no screen or no data) and has
   no score.
8. **Close the run.** Run `po_journey_catalog.py render` and `lint`, then write
   `runs/<run-id>/SUMMARY.md`: the scorecard, the overall UX grade out of 100,
   the change since the previous run (`compare <old> <new>`), ranked UX suggestions, ambiguities, and what was not tested.
9. **Retest.** When the findings of a run are reported fixed, run the whole plan again on the new
   build, not only the fixed steps: fixes regress neighbouring screens.

## Scoring

Execution (0-100): goal completed unaided 40 (with recovery 20, blocked 0), on-screen numbers equal
the expected totals 30, ledger invariants hold afterwards 15, no console or unexpected network
errors 15.

Experience (0-100): the seven dimensions of
[`e2e/agentic/rubric.yaml`](../../apps/development-time/SitePulse/e2e/agentic/rubric.yaml), each
1-5; experience = round((mean - 1) / 4 * 100). A score below 4 cites a screenshot or screen
element. Label findings as fact or judgment. The run's overall UX grade is the mean experience
score of its journeys.

Quadrant: ship-ready (execution >= 85, experience >= 70), works but painful (>= 85, < 70), looks
fine but broken (< 85, >= 70), rework (< 85, < 70).

An agent pass is never evidence that a rule holds and never marks an `@SC` scenario verified. A
confirmed defect gets a deterministic test in the cheapest layer when it is fixed.
