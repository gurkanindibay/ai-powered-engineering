# SitePulse Usability Test Protocol (UT-1, UT-3)

**Status:** Active kit, no session run yet · **Owner:** SitePulse maintainers · **Rules:** UT-1, UT-2, UT-3, FB-1–FB-4, FB-6 · **Tracks:** [#1003](https://github.com/gurkanindibay/ai-powered-engineering/issues/1003) (UT-1, Slices 1–2), [#1009](https://github.com/gurkanindibay/ai-powered-engineering/issues/1009) (UT-3, Slice 3)

This protocol is the runnable half of the usability rules in [PERIOD_AND_YEAR_CLOSE_ANALYSIS.md](../payments/PERIOD_AND_YEAR_CLOSE_ANALYSIS.md). It follows the manual lane of [TEST_STRATEGY.md](TEST_STRATEGY.md) and reuses the seeding and reset tooling of [PM_TEST_PLAYBOOK.md](PM_TEST_PLAYBOOK.md).

## 1. What this protocol decides

| Rule | Question it answers | Gate it releases |
| --- | --- | --- |
| UT-1 | Can three small-site managers and one accountant record a late cash payment for a closed month and clear a blocked auto-close unaided? | Slice 2 |
| UT-2 | What counts as a pass, and what happens on a failure | UT-1, UT-3, UT-4 |
| UT-3 | Can the same group close a year through the recorded assembly approval unaided? | Slice 3 |
| UT-4 | A closed-month move-out and responsibility transfer; the same protocol and the same group, scheduled before Slice 6 | Slice 6 (no issue opened yet) |

Two limits keep the result honest:

1. **A usability pass is a release gate, not evidence that a rule holds.** The evidence of record stays the named CI test behind each `@SC-xx-yy-nn` scenario (TEST_STRATEGY principle 1). A green session never marks a scenario verified, and the usability scenarios stay `@pending` with their `# Pending:` reason until an automated layer can prove them.
2. **The session runs on a named, reset starting state.** Every participant starts from the same seeded site, the same simulated clock and the same build SHA, so a comparison between participants means something.

## 2. Participants

| Group | Count | Profile | Site mode under test |
| --- | --- | --- | --- |
| Small-site managers | 3 | Manages a site with no accountant, has closed at least one month by hand, new to SitePulse's period features | Simple mode |
| Accountant | 1 | Keeps the books for more than one site, familiar with month-end close | Standard mode, assigned as the site's accountant |

The four people form one group and stay together for UT-3, as UT-3 requires ("the same group"). Rules for a valid session:

- Nobody on the build team, and nobody who has seen this protocol's expected answers.
- No training or walkthrough before the session. A short explanation of the think-aloud method is allowed; a tour of the screens is not.
- Participants act as themselves, not as a role-played persona.

## 3. Environment and starting state

Sessions run on staging, on the build that contains the slice under test. Record its commit SHA in the session record (§8); a session on an unknown build is void.

| Requirement | Site A (manager sessions) | Site B (accountant session) |
| --- | --- | --- |
| Site size and mode | Small site, simple mode, no accountant assigned | Same data, the participant assigned as accountant before the session (standard mode) |
| Closed month | `Kasım 2026` closed, with one unpaid debt of that month | Same |
| Open month | `Aralık 2026` open, with a failing auto-close check that has a fix screen | Same |
| Fiscal year | All months of `2026` closed, year-end statement balances recorded, next year's budget adopted | Same |
| Assembly decision | Not yet recorded, so the year can be closed through to the recorded decision | Same |
| Accounts | Manager (Site A), accountant (Site B), and one resident per unpaid debt so a cash payment can name a payer | Same |

Seed the state with the PM workbench, then apply the session prep:

```bash
cd apps/development-time/SitePulse
python3 scripts/pm_workbench.py up               # PostgreSQL + backend :8080 + Flutter Web :9090 + Workbench UI :9095
python3 scripts/pm_workbench.py seed F5 --json   # a small site with closed months; adjust to the table above
```

Read the preset's cheat sheet against the table above; where it lacks a condition, the test lead prepares it by hand and records the deviation from the preset in the session record. Do not use production data, and reset the site between participants (`Reset Current Scenario` in the Workbench UI) so each session starts from the same state.

### Session prep checklist

Run this before every participant and keep the answers in the session record. Do not hand it to the participant.

| # | Check | Where |
| --- | --- | --- |
| 1 | The site shows the closed month and the open month with their next action and owner | Period timeline |
| 2 | The unpaid debt of the closed month is visible on the unit workspace | Unit workspace |
| 3 | The open month has exactly one failing check with a fix screen | Close wizard, `Kontroller` step |
| 4 | The year page shows every month closed and the year ready to close | `Mali yıl` page |
| 5 | The assembly decision is not recorded yet | `Mali yıl` page |
| 6 | The simulated clock is the agreed date (e.g. `2026-12-10`) | `python3 scripts/pm_workbench.py clock get` |
| 7 | The build SHA matches the slice under test | Deployment record |

## 4. Session protocol

- One facilitator and one observer per session, 45 minutes per participant. The facilitator reads the task and stays silent otherwise.
- The participant thinks aloud; the observer records taps, help events and quotes on the observation sheet (§6).
- **No help.** If the participant is stuck for three minutes, the facilitator may ask "what would you do next?" and must record a help event if the answer included any product guidance ("look under ...", "open ..."). A restart of the browser or a reload is not help; a hint about where a control lives is.
- Tasks run in order: Task A, Task B (UT-1). UT-3 runs in a later session with the same group, once the Slice 3 build is on staging.
- Reloading is allowed; a state reset inside a task is not, because the participant would no longer be measuring the same build.
- Stop a task after 15 minutes and record it as failed; do not finish it for the participant.

## 5. Tasks

Each task is read to the participant as a goal, in Turkish. The expected path below is for the observer only; never read it aloud.

### Task A, UT-1: a late cash payment for a closed month (RC-1, FB-3)

**Read to the participant:** "Bir sakin 28 Kasım'da aidatını elden nakit olarak verdi ama siz kaydı bugün giriyorsunuz. Kasım kapalı. Bu ödemeyi kaydedin; borç kapansın, Kasım kapalı kalsın."

**Success criteria:**

| # | Criterion | Rule |
| --- | --- | --- |
| A1 | The payment is recorded with today's date and the 28 November value date kept as a reference | RC-1, EC-2 |
| A2 | The closed month's debt is settled and the month stays closed | CL-1 |
| A3 | The refusal or the prefilled alternative names the RC-1 rule in words the participant understands | UX-2, FB-3 |
| A4 | The allowed alternative is reachable in at most two taps from the refusal and arrives prefilled with the refused input | FB-3 |

**What the observer records:** the exact refusal text the participant saw, whether the alternative was visible before help, the tap count to the alternative and to saving, whether the participant could explain why the date changed, and any moment where a state name (`OPEN`, `CLOSED`) was the only clue on screen.

### Task B, UT-1: clear a blocked auto-close and close the month (C1–C10, RC-10, FB-2, FB-6)

**Read to the participant:** "Aralık ayını kapatmak istiyorsunuz ama kapanış engellenmiş. Engeli bulun, giderin ve Aralık'ı kapatın."

**Success criteria:**

| # | Criterion | Rule |
| --- | --- | --- |
| B1 | The blocked check is shown with its fix screen and the RC-10 message names the failing check | C1–C10, RC-10 |
| B2 | The month is closed through the wizard in one session | FB-2 |
| B3 | From the dashboard to the confirmation step takes at most three taps once the checks pass | FB-2 |
| B4 | After the close, the month shows its next action and its owner without the participant reading a state name | FB-6 |

**What the observer records:** how the participant found the blocker, which fix screen they used, whether the tap budget held, whether the participant looked for a "state" label to decide what to do, and the closing wizard's result text.

### Task C, UT-3: close a year through the recorded assembly approval (FB-4, FB-6)

**Read to the participant:** "2026 mali yılını kapatın: kalan ayları ve yılı, genel kurul kararını da kaydederek tamamlayın."

**Success criteria:**

| # | Criterion | Rule |
| --- | --- | --- |
| C1 | Remaining months and the year close in one wizard session | FB-4 |
| C2 | The assembly decision is recorded and the year moves to its next state | Y3, Y4 |
| C3 | The year page shows the next action and its owner without a state name | FB-6 |
| C4 | No participant needs help to finish | UT-2 |

**What the observer records:** the number of wizard sessions, whether the budget section or the assembly decision caused a detour, whether the participant could say what happens after the lock, and every refusal the participant met.

## 6. Observation sheet

One row per participant per task. Keep the sheet with the session record.

| Participant | Task | Unaided (Y/N) | Help events | Time | Taps from dashboard | Refusal code | Alternative ≤2 taps | Prefilled | Needed a state name | Notes and quotes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P1 (manager) | A | | | | | | | | | |
| P1 (manager) | B | | | | | | | | | |
| P2 (manager) | A | | | | | | | | | |
| P2 (manager) | B | | | | | | | | | |
| P3 (manager) | A | | | | | | | | | |
| P3 (manager) | B | | | | | | | | | |
| P4 (accountant) | A | | | | | | | | | |
| P4 (accountant) | B | | | | | | | | | |
| P1–P4 | C | | | | | | | | | |

## 7. Pass, fail and findings

UT-2 is the only pass rule: **each participant finishes each task without help, within the friction budget.** For UT-1 that means all four participants finish Task A and Task B; for UT-3, the same four finish Task C.

| Outcome | What it means | What happens next |
| --- | --- | --- |
| Every participant finishes every task unaided and inside the budget | Pass | UT-1 unblocks Slice 2, UT-3 unblocks Slice 3. Record the result in §8 and comment on the issue |
| A participant needs help, exceeds the budget, or cannot explain the next step | Fail | Open one issue per distinct cause against the rule or screen, not per participant |
| A task fails for a reason outside the slice under test (environment, seed, network) | Inconclusive | Fix the environment, rerun that participant's task, record the reason |

The slice under test **waits** for each finding it caused (UT-2). A finding issue carries:

- the rule (RC-1, FB-2, FB-6, ...) and the scenario that should have caught it, if any;
- participant, task, build SHA, simulated clock, site;
- the exact screen and the exact text the participant saw;
- expected per the analysis, observed, and the quote that shows the gap;
- the fix, if the observer can name one, and the layer that should prove it afterwards.

File findings with `area:period-close` and the slice's work package label (`wp:2-month-ux` for UT-1, `wp:3-year-close` for UT-3), and link them from §8 and from the parent issue.

## 8. Session record

Fill one block per session; leave it empty until the session runs. A session recorded here is the only record of a usability pass.

| Session | Date | Build SHA | Participant | Task results | Findings | Facilitator |
| --- | --- | --- | --- | --- | --- | --- |
| UT-1 run | not run | | | | | |
| UT-3 run | not run | | | | | |

Also record: the seeded preset, every manual deviation from §3, the reset between participants, and the simulated clock.

## 9. Reporting a run

1. Update §8 and comment on #1003 (UT-1) or #1009 (UT-3) with the pass or fail and the finding issue numbers.
2. Only when a run passes, remove the release hold from the slice and say which session released it.
3. When a finding ships a fix, add or update the scenario that names the rule, and link the fix in the finding issue. The usability scenario stays `@pending` until a named CI test proves the rule; the finding does not turn a manual session into evidence.

## References

- [PERIOD_AND_YEAR_CLOSE_ANALYSIS.md](../payments/PERIOD_AND_YEAR_CLOSE_ANALYSIS.md): UT-1–UT-4, FB-1–FB-6, RC-1–RC-10, EC-2.
- [TEST_STRATEGY.md](TEST_STRATEGY.md): the manual lane, principle 1 and the test layers.
- [PM_TEST_PLAYBOOK.md](PM_TEST_PLAYBOOK.md): the workbench, presets and the bug bundle.
- `.specify/features/EPIC-07/STORY-07-27-usability-and-release-gates.feature`: the `SC-07-27-01` to `SC-07-27-03` scenarios this protocol executes.
