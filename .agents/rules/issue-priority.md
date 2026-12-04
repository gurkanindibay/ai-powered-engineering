---
description: Grade new and existing issues consistently, then choose unclaimed work by priority and readiness.
trigger: always_on
---

# Issue Priority and Selection (All Agents)

Use this rule with [AGENTS.md rule 10](../../AGENTS.md) and [.agents/rules/issue-claim-labels.md](issue-claim-labels.md). Priority is a work queue order, not an estimate of issue severity alone.

## Priority scale

Every open issue should have exactly one of `priority:P1`, `priority:P2`, or `priority:P3`:

| Label | Meaning | Score |
|---|---|---:|
| `priority:P1` | Do next: high impact, timely, and ready enough to start | 70–100 |
| `priority:P2` | Schedule: worthwhile work that follows P1 work or needs sequencing | 45–69 |
| `priority:P3` | Later: low impact, low urgency, or exploratory work | 0–44 |

Grade each factor from 1 (low) to 5 (high). Use evidence in the issue body, linked findings, and current project context. Do not lower impact to hide a large effort; effort contributes only 10% of the score.

| Factor | Weight | 1 | 3 | 5 |
|---|---:|---|---|---|
| Impact | 40% | Local polish or isolated inconvenience | Material workflow or quality improvement | Broad user, security, data, or core-system impact |
| Urgency | 30% | No known deadline or active blocker | Needed in the current planning window | Active incident, release blocker, or immediate risk |
| Readiness | 20% | Scope or acceptance criteria unclear; dependency unresolved | Mostly understood; some planning needed | Clear acceptance criteria and can start now |
| Effort | 10% inverse | Small and bounded | Moderate | Large or cross-cutting |

The score is `round((impact×40 + urgency×30 + readiness×20 + (6−effort)×10) / 5)`. Map scores 70–100 to P1, 45–69 to P2, and 0–44 to P3. `issue_grade.py` records the factor values and score in a hidden issue-body marker when `--apply` is used. Regrade when impact, urgency, readiness, or scope materially changes. A human may override the recommendation by changing the priority label; explain the override in the issue. The selector ignores a recorded score/readiness marker when its score maps to a different priority label. After an override, update the factor ratings and run `issue_grade.py --apply` if the rubric should reflect the new priority; if the override remains intentional, the marker stays out of within-priority ranking.

`issue_grade.py --apply` uses a temporary, unique `priority-grade:*` label and GitHub's issue-event order to serialize simultaneous grades. The first update proceeds; a competing or stale update fails with a retry message. The tool adds the replacement priority before removing the previous one, rolls the label/body back if an API step fails, and removes its temporary lock label when it finishes. It only patches the issue body field and mutates priority labels individually, preserving claim labels.

## New issue intake

Before implementation starts, grade new issues with the rubric and assign one priority label. Issues created without enough context remain ungraded and must be clarified or triaged before an agent claims them. Mark unresolved dependencies with `blocked`; remove that label when the dependency clears. The `blocked` label is provisioned in this repository. Keep labels synchronized with the issue's current state.

## Agent selection procedure

1. Run `python3 scripts/issue_select.py --limit 10` (or add `--json` for automation). It lists open issues in priority order and excludes `in progress`, any `claim:*`, `blocked`, and `handover:pending` issues.
2. Choose the first eligible, graded candidate. Within a priority, the highest recorded score comes first; a score tie uses higher readiness, then oldest issue number/date. Ungraded issues appear last and are not implementation candidates until graded.
3. A direct user assignment takes precedence over queue order. If the highest candidate cannot proceed because information or a dependency is missing, mark it `blocked`, explain why, and choose the next candidate.
4. Immediately re-read the issue and verify it is still open and unclaimed. Then follow the claim procedure in `issue-claim-labels.md`; if claim refuses due to a concurrent owner, choose the next candidate.

The selector is advisory and does not claim or assign an issue. It does not override an explicit user request, a safety/production incident, or dependencies documented in the issue. The `priority` values in model/provider routing configuration are unrelated to issue priorities.
