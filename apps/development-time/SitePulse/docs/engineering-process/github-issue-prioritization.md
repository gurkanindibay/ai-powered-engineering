# GitHub issue prioritization

The Product Owner scores open GitHub issues before the harness chooses work. GitHub holds the priority, supporting evidence, and readiness for each issue. Use this policy when triaging a new issue or when its evidence, deadline, or dependencies change.

## Set up the repository labels

Before enabling label updates, a repository maintainer creates any missing labels: `priority:p0`, `priority:p1`, `priority:p2`, `priority:p3`, `priority:locked`, `needs-triage`, `ready-for-dev`, and `blocked`. The Product Owner can still return recommendations while the repository labels are being set up.

## Score the issue

Choose one value per dimension using evidence from the issue, reproduction steps, CI, a linked incident, or a maintainer-confirmed commitment. Apply the highest supported value in each dimension. Use SitePulse workflows such as submitting resident payments and recording ledger entries to assess whether the affected workflow is core.

| Dimension | Score | Evidence needed |
| --- | ---: | --- |
| Impact | 4 | Confirmed data loss, incorrect financial records, or an unavailable core workflow. |
| Impact | 3 | Affected users cannot complete a core workflow. |
| Impact | 2 | A workflow is degraded and has a practical workaround, or a non-core workflow is blocked. |
| Impact | 1 | A minor defect, routine maintenance, or documentation friction. |
| Impact | 0 | No concrete impact has been established. Treat the issue as needing triage. |
| Urgency | 3 | Harm is ongoing or a verified deadline is within 48 hours. |
| Urgency | 2 | A verified deadline is more than 48 hours away and within 7 days. |
| Urgency | 1 | A scheduled milestone is more than 7 days away. |
| Urgency | 0 | There is no verified time pressure. |
| Reach | 2 | Multiple sites or every user of the affected core workflow is affected. |
| Reach | 1 | One site or a defined group of users is affected. |
| Reach | 0 | The case is isolated or the scope is unknown. Record which applies. |

Use impact 4 for core workflow unavailability and impact 3 for a blocked group when the workflow still works for others. An unverified report can justify investigation. Record the missing evidence and leave its priority as-is when impact remains unestablished.

## Assign the priority

Apply the first matching row. Priority labels are mutually exclusive.

| Label | Rule |
| --- | --- |
| `priority:p0` | Confirmed ongoing data loss, incorrect financial writes still occurring, a widespread core workflow outage without a workaround, or a confirmed active security incident. Escalate a credible, unconfirmed P0 report for immediate human triage. |
| `priority:p1` | Impact is 4, or impact + urgency + reach is 6–9. |
| `priority:p2` | The total is 3–5. |
| `priority:p3` | The total is 0–2 and the evidence establishes impact. |

Give a confirmed, independently actionable prerequisite the highest effective priority of the open issues it directly blocks if that is higher than its own. Record the dependency and the issue that confers the priority. Recalculate when the dependency changes or closes. Keep the dependent issue blocked until its prerequisite is resolved. Flag dependency cycles or ambiguous blocking relationships for human triage.

Respect `priority:locked` as a maintainer override. Record the calculated recommendation for review and preserve the current priority label. Use `needs-triage` when impact cannot be established or a conflicting lock needs a maintainer decision.

## Readiness and queue order

Use `ready-for-dev` when the issue is clear enough to implement and verify. Use `blocked` when a dependency or decision prevents progress. Priority expresses importance even when an issue is blocked or still needs triage.

For harness selection, consider open issues with `ready-for-dev`, one priority label, resolved prerequisites, and no `blocked`, `needs-triage`, `in progress`, or `claim:*` labels. Select P0 before P1, P2, and P3. Within a band, use the oldest current `ready-for-dev` label assignment first, then the lowest issue number. If the readiness timestamp is unavailable, put that issue after dated issues in the same band and use the issue number to order undated issues. The dispatcher rechecks eligibility and uses the existing issue claim workflow before starting work. Active work continues when a higher-priority issue arrives.

For an issue currently labeled `ready-for-dev`, read the most recent `labeled` event whose `label.name` is `ready-for-dev` and use its `created_at` value. Fetch all pages, for example with `gh api --paginate repos/OWNER/REPO/issues/NUMBER/timeline`. Removing and reapplying the label starts a new ready period. [GitHub issue timeline API](https://docs.github.com/en/rest/issues/timeline#list-timeline-events-for-an-issue)

## Worked decisions

| Evidence | Decision |
| --- | --- |
| Residents at one site cannot submit payments, the failure is ongoing, and other sites can still pay. | Impact 3 + urgency 3 + reach 1 = **7, P1**. |
| The payment service is still writing incorrect amounts to the ledger. | **P0** through the ongoing incorrect financial writes rule. |
| A documentation fix at a single site has no committed deadline. | Impact 1 + urgency 0 + reach 1 = **2, P3**. |
| That P3 fix is then confirmed to be an actionable prerequisite for a P1 issue. | Effective **P1** while the dependency holds. Record the linked P1 and retain the base score in the rationale. |
| An issue says “payments broken” and supplies no reproduction, impact details, or incident link. | **Needs triage**. Preserve the current priority and request evidence. |

See the [Product Owner triage workflow](../../../../../.agents/skills/team-orchestration/references/product-owner-triage.md) for how an agent records recommendations and applies approved GitHub updates.
