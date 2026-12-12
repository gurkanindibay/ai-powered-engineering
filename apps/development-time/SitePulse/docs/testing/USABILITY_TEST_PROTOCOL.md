# SitePulse Usability Test Protocol (UT-1, UT-3)

**Status:** Active kit, no session run yet · **Owner:** SitePulse maintainers · **Rules:** UT-1, UT-2, UT-3, FB-1–FB-4, FB-6 · **Tracks:** [#1003](https://github.com/gurkanindibay/ai-powered-engineering/issues/1003) (UT-1, Slices 1–2), [#1009](https://github.com/gurkanindibay/ai-powered-engineering/issues/1009) (UT-3, Slice 3)

This protocol is the runnable half of the usability rules in [PERIOD_AND_YEAR_CLOSE_ANALYSIS.md](../payments/PERIOD_AND_YEAR_CLOSE_ANALYSIS.md). It follows the manual lane of [TEST_STRATEGY.md](TEST_STRATEGY.md) and reuses the seeding, clock and reset tooling of [PM_TEST_PLAYBOOK.md](PM_TEST_PLAYBOOK.md).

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

| Group | Count | Profile | Site and mode under test |
| --- | --- | --- | --- |
| Small-site managers | 3 | Manages a site with no accountant, has closed at least one month by hand, new to SitePulse's period features | Site A, simple mode |
| Accountant | 1 | Keeps the books for more than one site, familiar with month-end close | Site B, standard mode, assigned as the site's accountant |

The four people form one group and stay together for UT-3, as UT-3 requires ("the same group"). Rules for a valid session:

- Nobody on the build team, and nobody who has seen this protocol's expected answers.
- No training or walkthrough before the session. A short explanation of the think-aloud method is allowed; a tour of the screens is not.
- Participants act as themselves, not as a role-played persona.
- **Role limits are part of the product, not a workaround.** An accountant may close months and a year (`CL-3`, `PM-1`) but may not record the assembly decision (`Y4` is manager-only: the form is hidden for an accountant and the API answers `403`). Task C covers the accountant's part and stops there; a manager records the decision.

## 3. Environment and starting states

Sessions run on staging, on the build that contains the slice under test. Record its commit SHA in the session record (§8); a session on an unknown build is void.

UT-1 and UT-3 run as separate sessions on separate builds, so each has its own starting state and clock. Both start from the `F7` preset: the small-site preset where `Eylül 2026` is already closed while `Ekim` and `Kasım 2026` are still open ([PM_TEST_PLAYBOOK.md](PM_TEST_PLAYBOOK.md) §5 Pack B).

```bash
cd apps/development-time/SitePulse
python3 scripts/pm_workbench.py up                        # PostgreSQL + backend :8080 + Flutter Web :9090 + Workbench UI :9095
python3 scripts/pm_workbench.py seed F7 --json            # small site, Eylül 2026 closed, Ekim and Kasım 2026 open
python3 scripts/pm_workbench.py clock set 2026-11-19 --json   # UT-1
python3 scripts/pm_workbench.py clock set 2027-01-15 --json   # UT-3
```

Read the preset's cheat sheet against the tables below; where it lacks a condition, the test lead prepares it by hand and records the deviation in the session record. Do not use production data, and reset the site between participants (`Reset Current Scenario` in the Workbench UI) so each session starts from the same state.

### 3.1 UT-1 starting state, clock `2026-11-19`

`Ekim 2026` has ended (`2026-10-31`) and is still open, so it is the month the wizard may close; `Kasım 2026` is the current month and has not ended, so the dashboard must not offer it (`SC-07-15-02`).

| Item | State | Why / where |
| --- | --- | --- |
| `Eylül 2026` | Closed, with at least one unpaid debt (`A-3` or `A-5` in the `F7` cheat sheet; `A-2` and `A-4` are already paid for September) and its payer named | Task A's closed month |
| `Ekim 2026` | Ended and open, with at least one blocking close check | Task B's blocked month; with auto-close on, `Ekim`'s day-10 auto-close already failed on this check |
| `Kasım 2026` | Current month, open, not ended | Proves the dashboard offers no close action for a month that has not ended |
| Site A | Small site, no accountant, simple mode with auto-close on (set it in the site's period settings if the preset has it off) | Manager sessions |
| Site B | Same data, the participant assigned as accountant before the session (standard mode) | Accountant session |
| Clock | `2026-11-19` | Late September payment and a month whose close was blocked on the 10th |

**Creating the blocker for Task B.** The preset usually leaves `Ekim` closeable. Add exactly one blocking check and rehearse the fix yourself before the first participant:

- **C5, unmatched bank line (recommended):** enter one bank line dated in `Ekim 2026` from the bank statement screen and leave it unmatched. The fix screen is the same reconciliation screen.
- **C3, missing accrual:** assign an occupant to a unit with an effective date inside `Ekim 2026` after that month was accrued, so the month misses one accrual. The fix screen is the month's accrual screen.

Record the check you created and the exact path that clears it. If the preset already blocks `Ekim` on its own, use that check instead.

### 3.2 UT-3 starting state, clock `2027-01-15`

The fiscal year `2026` must be `CLOSING`, with one month still open so the year-close wizard actually closes a remaining month (`FB-4`), and with the year-close checks green.

| Item | State | Why / where |
| --- | --- | --- |
| `Eylül`–`Kasım 2026` | Closed | `YC1` needs every earlier month closed before the year close |
| `Aralık 2026` | Ended (`2026-12-31`) and still open, with no blocking check | The remaining month the wizard closes; `FB-4` |
| Fiscal year `2026` | `CLOSING` | `Y1` moves it when the clock passes the year end |
| Auto-close | Off for this session (the manager chose manual month close in the site settings) | Otherwise the system would close `Aralık` before the session |
| Year-close checks | `YC1`–`YC6` show no blocker in the year page | Run the check list in prep and resolve each one; record what you changed |
| `YC3` | Year-end statement balances recorded for the site's bank accounts | `YC3` compares each account's ledger balance with its statement |
| `YC6` | A `2027` operating budget exists in draft | `YC6` accepts a draft next-year budget |
| Auditor | None assigned | `RL-3` "no independent review" is only allowed when the site has no active auditor |
| Clock | `2027-01-15` | The year has ended and the remaining month can close |

**Preparing the state.** Seed `F7` at `2027-01-15`, then run one scheduler tick (or wait for the next scheduler run) so `Y1` moves `2026` to `CLOSING` and `Aralık` becomes closable:

```bash
python3 scripts/pm_workbench.py clock set 2027-01-15 --json
python3 scripts/pm_workbench.py clock tick --json
```

Close any month that is open before `Aralık 2026`, resolve the `YC` checks (statement balances, the `2027` draft budget) and turn auto-close off. The year page's check list is the proof: every `YC` check must be green before a participant starts.

### 3.3 Preparation checklist

Run this before every participant and keep the answers in the session record. Do not hand it to the participant.

| # | UT-1 check | UT-3 check |
| --- | --- | --- |
| 1 | `Eylül 2026` closed with an unpaid debt and a named payer | `Eylül`–`Kasım 2026` closed |
| 2 | `Ekim 2026` ended, open, with the recorded blocking check only | `Aralık 2026` ended, open, no blocking check |
| 3 | The `Ekim` fix path rehearsed end to end | `2026` shows `CLOSING` |
| 4 | `Kasım 2026` shows no close action on the dashboard | Every `YC` check green (statement balances, `2027` draft budget) |
| 5 | Clock `2026-11-19` | Auto-close off; no auditor assigned |
| 6 | Site A small/simple; Site B accountant assigned before the session | Clock `2027-01-15` |
| 7 | Build SHA matches the slice under test | Build SHA matches Slice 3 |

## 4. Session protocol

- One facilitator and one observer per session, 45 minutes per participant. The facilitator reads the task and stays silent otherwise.
- The participant thinks aloud; the observer records taps, help events and quotes on the observation sheet (§6).
- **No help.** If the participant is stuck for three minutes, the facilitator may ask "what would you do next?" and must record a help event if the answer included any product guidance ("look under ...", "open ..."). A restart of the browser or a reload is not help; a hint about where a control lives is.
- Tasks run in order: Task A, Task B (UT-1). UT-3 runs in a later session with the same group, once the Slice 3 build is on staging.
- **UT-3 has one environment step between its two parts.** The build has no UI for the `Y3` signature (`CLOSED → AUDITED`; the auditor surface is deferred to #995 in `GUI_TEST_PLAN.md` row `07-24`). After the participant closes the year, the facilitator records the manager's `RL-3` "no independent review" declaration for the year through the API, then hands the screen back:

  ```bash
  # as the site manager; the year must be CLOSED and the site must have no active auditor
  curl -sS -X POST "$SITEPULSE_API/api/v1/fiscal-years/2026/audit-report/sign" \
    -H "Authorization: Bearer $MANAGER_TOKEN" -H 'Content-Type: application/json' \
    -d '{"no_independent_review": true}' | jq .status
  ```

  The observer records `C2` as starting from the `AUDITED` year and notes the facilitator step. Once #995 ships the `Y3` screen, the participant does this step too and the note leaves the protocol.
- Reloading is allowed; a state reset inside a task is not, because the participant would no longer be measuring the same build.
- Stop a task after 15 minutes and record it as failed; do not finish it for the participant.

## 5. Tasks

Each task is read to the participant as a goal, in Turkish. The expected path below is for the observer only; never read it aloud.

### Task A, UT-1: a late cash payment for a closed month (RC-1, FB-3)

**Read to the participant:** "Bir sakin 28 Eylül'de aidatını elden nakit olarak verdi ama kaydı bugün giriyorsunuz. Eylül kapalı. Bu ödemeyi kaydedin; borç kapansın, Eylül kapalı kalsın."

**Success criteria:**

| # | Criterion | Rule |
| --- | --- | --- |
| A1 | The payment is recorded with today's date and the 28 September value date kept as a reference | RC-1, EC-2 |
| A2 | The closed month's debt is settled and the month stays closed | CL-1 |
| A3 | The refusal, or the prefilled alternative, names the RC-1 rule in words the participant understands | UX-2, FB-3 |
| A4 | The allowed alternative is reachable in at most two taps from the refusal and arrives prefilled with the refused input | FB-3 |

**What the observer records:** the exact refusal text the participant saw, whether the alternative was visible before help, the tap count to the alternative and to saving, where the value date ended up (a value-date field, the description, or nowhere), and any moment where a state name (`OPEN`, `CLOSED`) was the only clue on screen.

**Entry point.** The manual collection screen ("Manuel Tahsilat Girişi") has no payment-date field as of this writing, so the refusal may be unreachable from the UI. If the participant cannot find any way to enter the payment's date, record it as a finding against the RC-1 entry point (`EC-2`) and mark A1–A4 as not observed; never invent a path for them.

### Task B, UT-1: clear a blocked auto-close and close the month (C1–C10, RC-10, FB-2, FB-6)

**Read to the participant:** "Ekim ayını kapatmak istiyorsunuz ama kapanış engellenmiş. Engeli bulun, giderin ve Ekim'i kapatın."

**Success criteria:**

| # | Criterion | Rule |
| --- | --- | --- |
| B1 | The blocked month names its failing check in Turkish, and the RC-10 summary names how many checks block the close | C1–C10, RC-10 |
| B2 | The participant reaches the check's fix screen and clears it without help (record whether the check links to it, or the participant has to find it) | FB-3, RC-10 |
| B3 | The month is closed through the wizard in one session | FB-2 |
| B4 | From the dashboard to the confirmation step takes at most three taps once the checks pass | FB-2 |
| B5 | After the close, the month shows its next action and its owner without the participant reading a state name | FB-6 |
| B6 | The current month (`Kasım 2026`) offers no close action, so only the blocked month asks for one | `SC-07-15-02`, FB-1 |

**What the observer records:** how the participant found the blocker, which fix screen they used, whether the tap budget held, whether the participant looked for a state label to decide what to do, and the wizard's result text.

### Task C, UT-3: close a year through the recorded assembly approval (FB-4, FB-6)

Task C has two parts, split by the product's role rules. `C1` is for every participant; `C2` is manager-only and is not attempted by the accountant.

**Read to the participant (C1):** "2026 mali yılını kapatın: kalan ayı ve yılı tek oturumda tamamlayın."
**Read to the participant (C2, manager):** "Genel kurul kararını kaydedin ve yılı kilitleyin."

**Success criteria:**

| # | Criterion | Rule |
| --- | --- | --- |
| C1.1 | The remaining month (`Aralık 2026`) and the year close in one wizard session | FB-4 |
| C1.2 | The year close states what it froze (snapshot) in words the participant understands | Y2 |
| C1.3 | After the year closes, the year page names its next action and owner (record the audit sign-off) without the observer relying on a state name | Y3, FB-6 |
| C2.1 | A manager records the assembly decision (approval) and the year locks | Y4, T7 |
| C2.2 | The accountant's row records that the form is not offered to the accountant, and why | Y4 role gate |
| C2.3 | No participant needs help to finish the parts their role allows | UT-2 |

**What the observer records:** the number of wizard sessions, the year-close check list (any detour), whether the participant could say what happens after the lock, the facilitator's `Y3` API step, and every refusal the participant met.

## 6. Observation sheet

One row per participant per task, plus the facilitator's two observations. Keep the sheet with the session record.

| Participant | Task | Unaided (Y/N) | Help events | Time | Taps from dashboard | Refusal code | Alternative ≤2 taps | Prefilled | Needed a state name | Notes and quotes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P1 (manager) | A | | | | | | | | | |
| P1 (manager) | B | | | | | | | | | |
| P1 (manager) | C1 | | | | | | | | | |
| P1 (manager) | C2 | | | | | | | | | |
| P2 (manager) | A | | | | | | | | | |
| P2 (manager) | B | | | | | | | | | |
| P2 (manager) | C1 | | | | | | | | | |
| P2 (manager) | C2 | | | | | | | | | |
| P3 (manager) | A | | | | | | | | | |
| P3 (manager) | B | | | | | | | | | |
| P3 (manager) | C1 | | | | | | | | | |
| P3 (manager) | C2 | | | | | | | | | |
| P4 (accountant) | A | | | | | | | | | |
| P4 (accountant) | B | | | | | | | | | |
| P4 (accountant) | C1 | | | | | | | | | |
| P4 (accountant) | C2 | N/A | — | — | — | — | — | — | — | Not offered to an accountant (C2.2); do not score as a failure |

**FB-1 observation (facilitator, after Task B, UT-1 only):** advance the clock to the next auto-close day (`python3 scripts/pm_workbench.py clock set 2026-12-10 --json`) and tick the scheduler. Record whether the passing month (`Kasım 2026`) closed itself with no manager period action and whether the dashboard asks for anything else. A request for a period action here is a finding against `FB-1`.

| Observation | Result | Notes |
| --- | --- | --- |
| FB-1: a passing month auto-closes with no manager action | | |

## 7. Pass, fail and findings

UT-2 is the only pass rule: **each participant finishes each task without help, within the friction budget.** For UT-1 that means all four participants finish Task A and Task B; for UT-3, the same four finish the parts their role allows (`C1` for all, `C2` for the managers).

| Outcome | What it means | What happens next |
| --- | --- | --- |
| Every participant finishes every task unaided and inside the budget | Pass | UT-1 unblocks Slice 2, UT-3 unblocks Slice 3. Record the result in §8 and comment on the issue |
| A participant needs help, exceeds the budget, or cannot explain the next step | Fail | Open one issue per distinct cause against the rule or screen, not per participant |
| A task cannot be attempted because the entry point is missing (for example no payment-date field for Task A) | Fail, product gap | The slice under test waits; the finding names the missing entry point and the rule it breaks |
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

Also record: the seeded preset and clock, every manual deviation from §3 (the blocker you created, the `YC` steps you resolved), the facilitator's `Y3` API step, the reset between participants, and the FB-1 observation.

## 9. Reporting a run

1. Update §8 and comment on #1003 (UT-1) or #1009 (UT-3) with the pass or fail and the finding issue numbers.
2. Only when a run passes, remove the release hold from the slice and say which session released it.
3. When a finding ships a fix, add or update the scenario that names the rule, and link the fix in the finding issue. The usability scenario stays `@pending` until a named CI test proves the rule; the finding does not turn a manual session into evidence.

## References

- [PERIOD_AND_YEAR_CLOSE_ANALYSIS.md](../payments/PERIOD_AND_YEAR_CLOSE_ANALYSIS.md): UT-1–UT-4, FB-1–FB-6, RC-1–RC-10, C1–C10, Y1–Y4, EC-2, RL-3.
- [TEST_STRATEGY.md](TEST_STRATEGY.md): the manual lane, principle 1 and the test layers.
- [PM_TEST_PLAYBOOK.md](PM_TEST_PLAYBOOK.md): the workbench, presets, the `F7` site and the bug bundle.
- `.specify/features/EPIC-07/STORY-07-27-usability-and-release-gates.feature`: the `SC-07-27-01` to `SC-07-27-04` scenarios this protocol executes.
