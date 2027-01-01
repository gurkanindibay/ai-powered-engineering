# Journey-based browser tests

End-to-end tests where an agent plays a user and pursues a goal in a real browser. Policy:
[test strategy](../TEST_STRATEGY.md#agentic-screen-based-journey-tests). Procedure:
[run rule](../../../../../../.agents/rules/agentic-journey-testing.md).

## Layout

| Path | What it holds | Who edits it |
| --- | --- | --- |
| `catalogue/<role>.json` | What to test: one entry per journey | People and testers, when the app changes |
| `JOURNEY_PLAN.md` | The catalogue as tables | Generated |
| `runs/<date>-<build>/` | Everything one run produced | That run only |
| `HISTORY.md` | One line per run | Generated |

`scripts/po_journey_catalog.py` (`--help`) checks and generates. A harness test runs `lint`, so CI
fails on a broken catalogue, a stale generated file or a journey changed without a new revision.

## Changing journeys

Journeys follow the app. An ID names one job for one role and is never reused.

| What happened | Do |
| --- | --- |
| New feature or flow | Add a journey with the next free ID, `rev` 1 |
| Screens moved or renamed, the job is the same | Nothing: goals name no screens |
| The job changed (goal, persona, preset or stages) | Change it and raise `rev` |
| The feature was removed | `status: retired` with `retired_reason`; keep the entry |
| One journey became two | Retire it and add two new IDs |

Result `status` is `scored` (also for a blocked journey, with 0 for goal completed),
`not_testable` (could not be attempted, no score) or `pending`.

`due` lists active journeys never scored at their current revision. `compare <old> <new>` compares
only journeys whose goal, persona, preset and stages are the same in both runs, so a changed
journey does not look like a UX gain or loss.

## Results

```text
runs/2026-12-24-5010196d/
  run.json          scores per journey with the revision and fingerprint that were run
  SUMMARY.md        grade, what to fix first, suggestions, what was not tested
  AMBIGUITIES.md    unclear requirements and the choice the tester made
  J-MGR-01.md       one report per journey
  screens/          at most three screenshots per report, never a password
  gaps/, verify/    optional extra coverage and fix checks; not part of the grade
```

Every journey report starts with the same two parts, so runs can be parsed and compared:

```text
# J-MGR-01: <journey title>

**Execution N/100 · Experience N/100 · Quadrant: <quadrant>**
```

The report also says how its ledger points were earned: by the ledger invariant script, or by
reconciling on-screen and database figures without it.

A run's `kind` is `full` (every active journey) or `targeted`. A closed run is history: do not
rewrite its scores or reports. Fixes are confirmed by a new run.

## Running one

```bash
python3 scripts/po_journey_catalog.py new-run --build "$(git rev-parse --short=8 HEAD)"
```

```bash
python3 scripts/po_journey_catalog.py record <run> J-MGR-01 --execution 90 --experience 64 --issue 123
```

```bash
python3 scripts/po_journey_catalog.py render
```
