---
description: Grade new and existing issues consistently, then choose unclaimed work by priority and readiness.
trigger: always_on
---

# Issue Priority and Selection (All Agents)

Operationalizes [AGENTS.md rule 10](../../AGENTS.md) with [issue-claim-labels.md](issue-claim-labels.md). Priority defines queue order, not severity alone (unrelated to model routing `priority`).

## Priority scale & rubric

Every open issue gets exactly one label:

| Label | Meaning | Score |
|---|---|---:|
| `priority:P1` | Do next: high impact, timely, ready | 70–100 |
| `priority:P2` | Schedule: worthwhile work following P1 or needing sequencing | 45–69 |
| `priority:P3` | Later: low impact, low urgency, or exploratory | 0–44 |

Grade each factor `1` (low) to `5` (high) from issue evidence (never lower impact to hide effort):

| Factor | Weight | 1 | 3 | 5 |
|---|---:|---|---|---|
| Impact | 40% | Local polish / isolated inconvenience | Material workflow or quality gain | Broad user, security, data, or core-system impact |
| Urgency | 30% | No deadline or active blocker | Needed in current planning window | Active incident, release blocker, or immediate risk |
| Readiness | 20% | Scope/AC unclear or dependency unresolved | Mostly understood; minor planning needed | Clear AC; ready to start now |
| Effort | 10% inv. | Small and bounded | Moderate | Large or cross-cutting |

**Score**: `round((impact×40 + urgency×30 + readiness×20 + (6−effort)×10) / 5)`.

- Apply with `python3 scripts/issue_grade.py --apply` (writes a hidden score/factor marker, serializes concurrent grades via a temporary `priority-grade:*` lock label, preserves claim labels, and rolls back on failure—retry if a concurrent update wins).
- Regrade when factors or scope materially change. Humans may override the priority label with an explanation; `issue_select.py` ignores a recorded marker whose score disagrees with the current label until regraded.

## Intake & selection procedure

- **Intake**: grade new issues before implementation; leave under-specified issues ungraded until triaged. Sync the `blocked` label with unresolved dependencies.
- **Select**:
  1. Run `python3 scripts/issue_select.py --limit 10` (`--json` for automation). Excludes `in progress`, `claim:*`, `blocked`, and `handover:pending`.
  2. Pick the first eligible **graded** issue (order: P1→P2→P3, higher score, higher readiness, oldest issue). Ungraded issues appear last and must be graded before claiming.
  3. Direct user assignments or active incidents override queue order. If the top candidate lacks info or has an unresolved dependency, label it `blocked`, explain why, and pick the next candidate.
  4. Immediately re-read the issue to confirm it is open and unclaimed, then claim via [issue-claim-labels.md](issue-claim-labels.md) (if a concurrent claim wins, take the next candidate).
