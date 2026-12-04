# Product Owner GitHub triage

Use this workflow when asked to prioritize an issue, rank the backlog, or apply priority labels. Read the [GitHub issue prioritization policy](../../../../apps/development-time/SitePulse/docs/engineering-process/github-issue-prioritization.md) for the scoring table, overrides, and queue order.

1. Read the open issue, current labels, maintainer decisions, and relevant linked evidence. For backlog triage, also read the dependencies that can affect the requested issues. Use the latest confirmed facts and identify unknowns.
2. Calculate impact, urgency, and reach. Apply the P0 override, score bands, and confirmed dependency inheritance from the policy. Keep the base and effective priorities visible when inheritance changes the band. Surface credible unconfirmed P0 reports immediately for maintainer triage.
3. Report each issue with its current label, base score and priority, effective recommendation, evidence links, missing information, and readiness. For an unresolved dependency, identify the issue preventing progress. Group actionable items in queue order and include the reason for any skipped item.
4. When authorized to apply triage, fetch the issue again before writing. If it changed, reassess against the current evidence and labels. Respect `priority:locked`. Add `needs-triage` when the policy calls for it and preserve the current priority if impact is unknown. Once resolved, clear `needs-triage` if the agent is authorized to manage it. Ensure exactly one priority label on scored, unlocked issues. Preserve labels unrelated to triage. Record a short rationale with the three scores, evidence, effective priority, and any override or dependency. Skip duplicate updates when the decision and its basis are unchanged.
5. Return the ordered recommendations or the GitHub changes actually applied. Claiming an issue or starting a run requires a separate dispatch action.

For example, a rationale can read: “P1 (7). Impact 3 because residents cannot submit payments, urgency 3 because the failure is ongoing, and reach 1 because the incident confirms one affected site. Ready for development. Evidence: linked incident and reproduction.”
