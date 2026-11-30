# Engineering harness cockpit analysis

**Status:** Proposal. **Baseline:** master at `807ab323b`.

## Recommendation

Add a Cockpit overview to the existing local Harness Console at `/`. Put **Needs attention**, **Provider quota** and **Review dispatch** at the top. Keep the run board, timeline and command history available below or through drill-down views. A developer should be able to tell which provider can accept work, why a PR is waiting and which action can move it forward from one page.

The existing console already serves a provider strip, run board and operator commands over loopback. Its status APIs and event stream give the cockpit a starting point. Link the proposed GitHub Pages status report for acceptance criteria and CI evidence. Keep the operational view and its controls on the developer host. [Console UI](../../../../../scripts/harness_console/ui.html) · [Console HTTP routes](../../../../../scripts/harness_console/web.py) · [Harness status report analysis](harness-status-report-analysis.md)

## Provider quota

Build the inventory from configured quota pools and eligible registry targets. Group model and T3 instance aliases under the quota pool they draw from and expand a row to show model availability. Include configured pools with no usage or probe evidence. The registry and quota configuration are the source for the inventory, including separate Gemini CLI and Gemini API capacity where configured and paid DeepSeek overflow through Copilot. [T3 registry](../../../../../config/engineering-harness/t3-registry.json) · [Quota configuration](../../../../../scripts/token_tracker/quotas.py)

| Display | What the operator can learn |
| --- | --- |
| Pool and capacity type | Which models and instances share quota and whether usage is measured in subscriptions, requests, tokens or an estimated USD budget. |
| Availability | Healthy, throttled, exhausted, unavailable or unknown. Show separate freshness and evidence labels for live probe, cached probe, ledger estimate or manual snapshot. |
| Usage and reset | Utilization and its window where measured, reset time where supplied, last observation and reason. For paid overflow, show estimated spend, effective budget and remaining amount as decimal values. |
| Routing impact | Which configured targets remain eligible, which are excluded and why. Show paid overflow when routing could use it. |
| Actions | **Check now** for a selected pool and an explicit **Check all**. Show whether the result came from cache or a live request and flag when a check can consume usage. |

The current health query can synthesize healthy rows at zero utilization when the ledger cannot be read. The cockpit needs explicit evidence and freshness fields before it can present those rows as observed capacity. A successful canary shows that a request worked at a point in time. Show percentage or reset time only when evidence supports it. Label last known values as stale when their source expires, and preserve the existing live quota gate for dispatch regardless of what the page last displayed. Reading the page or reconnecting to its stream should never trigger a provider check. [Health read model](../../../../../scripts/harness_console/queries.py) · [Probe behavior](../../../../../scripts/token_tracker/probe.py) · [Dispatch preflight](../../../../../scripts/harness_console/service.py)

## Reviewer status and activation

Show the review listener, each PR review round and the review bot connection as separate signals. A listener may be dormant with zero active reviews, and an active listener can have a PR parked for quota. A dispatched payload can be awaiting pickup and an exited reviewer may still have posted a review. Use fresh process or transport evidence for liveness and GitHub review evidence for the outcome. [Review dispatcher](../../../../../scripts/review_dispatcher.py) · [Review queue](../../../../../scripts/pr_review_queue.py) · [Review rounds](../../../../../.agents/rules/pr-review-rounds.md)

| What the operator sees | What the cockpit does |
| --- | --- |
| Listener ready or starting | Show event source, last heartbeat or processed event, and any webhook fallback. Report ready when the managed listener confirms readiness. |
| Listener dormant | Explain the normal idle timeout. Offer **Activate review service** to reopen the activity window and ensure one managed listener is running. |
| Listener stopped, degraded or unknown | Show the available reason, last seen time and a short log excerpt. Offer activation for a stopped listener and an explicit retry after a startup failure. |
| PR waiting | Show PR and head, CI and readiness, queue age, and whether it is waiting for green CI, a ready event, a qualified provider or transport pickup. For quota parking, include an estimated retry time when available. |
| Review running or dispatched | Show provider, model, transport, last verified activity and a thread or log link where available. Use **Dispatched** until there is positive evidence of a running worker. |
| Review completed or failed | Link the review and record its disposition for the matching round. Show failure stage and reason if dispatch or execution failed. |

Today, `review-activate` updates activity state. `review-serve` runs the listener and can exit on inactivity. The stack launcher manages the general `serve` coordinator, which has a separate job. Add a reviewer service owner with process identity, singleton startup, readiness, last event and exit reason. The activation action should report **Starting**, **Active** or a concrete failure, and concurrent clicks should return the same in-progress operation. [Coordinator commands](../../../../../scripts/harness_coordinator.py) · [Stack lifecycle](../../../../../scripts/harness_stack.py)

**Round ownership and retry policy:** a round is identified by the dispatcher's key (PR number, current head, CI state, reason and author submission time). Both the listener and a one-shot recheck acquire the same per-round file lock before checking or changing dispatch state. The dispatcher fetches current GitHub queue data and performs a live provider probe; the page supplies only a PR number. Drafts, stale or closed PRs, non-green CI, missing ready submissions, already-reviewed rounds and provider exhaustion are blocked with a reason. A confirmed posted review is terminal for that round. A known launcher error may fall through to another configured model. A successful process exit without a visible review, or a transport timeout with an unclear result, becomes `verification_pending`; further dispatch is blocked until an operator checks GitHub and explicitly confirms that no review was posted. Quota parking records exhausted pools and the estimated resume time when known.

The **Recheck review eligibility** action processes the current round through the existing dispatcher. The drill-down retains current and previous round records, provider/model/transport, dispatch and verification times, posted review evidence, failure stage and reason, and thread or log links when available. Treat activation, dispatch acceptance, worker liveness and a posted review as separate events. [Review dispatcher](../../../../../scripts/review_dispatcher.py)

## Additional views and controls

| Priority | View | Useful signals and actions |
| --- | --- | --- |
| First release | Needs attention | Exhausted pools blocking work, unresolved startup errors, parked PRs, stale leases, pending handovers and escalations. Link to the affected row and show its next available action. |
| First release | Run board and command receipts | Show run or issue owner, stage, provider, gate result and last activity. Reuse the existing command history to distinguish request acceptance, coordinator acknowledgement and observed outcome. |
| Next | Run interventions | Surface existing pause, resume and steer actions on the selected run with its scope visible. Offer handover from a detail view with the checkpoint and destination. |
| Next | Delivery and evidence | Link the exact PR head, CI checks, artifacts and review outcome. Highlight the oldest waiting review and summarize queue age, failure counts and quota parking over time where history is available. |
| Later | Capacity and diagnostics | Show gate durations, lease expiry, provider usage trends, paid overflow and handover reasons. Provide a bounded, redacted log tail and links to authorized diagnostics. |

Keep kill, takeover, budget overrides and approval controls in the existing operator controls with target details and confirmation for changes that interrupt work or change spending authority. The cockpit should direct the operator to GitHub for PR readiness, approvals and merges. [Console commands](../../../../../scripts/harness_console/service.py) · [Harness operator guidance](engineering-harness.md#unified-local-control-console--mcp-adapter-phase-5)

## Implementation slices and acceptance

1. **Read model and page.** Extend the existing console with quota evidence and review snapshots. Each section reports source, observation time and error independently. Snapshot refresh and stream reconnect read stored state. When the ledger is missing, quota displays unknown. When the listener is dormant, the page gives the reason. When GitHub is unavailable, the console keeps the last known PR rows with an age and error.
2. **Activation and explicit provider checks.** Add typed actions to the local console using its loopback, Host, Origin and CSRF controls. Bind targets to configured providers or the managed reviewer service. Record the requested action, scope, time, correlation ID and outcome. Verify that two activation requests start at most one listener, a healthy response requires readiness evidence, startup errors remain visible, and passive page traffic starts no provider probes.
3. **PR drill-down and review recheck.** Show current and previous rounds with evidence and recheck eligibility under the round ownership and retry policy above. Verify that stale heads, draft PRs, pending or failed CI and previously handled rounds cannot launch a reviewer. With every qualified provider exhausted, verify that the round parks and shows an actionable reason.
4. **Run controls and history.** Reuse existing command validation and acknowledgement semantics. Verify that a queued command stays pending until acknowledgement and that failures retain their reason. Add trend views when enough history is retained to explain gaps and changes.

For the first release, use one developer host and repository at a time. Before adding remote or shared access, define operator identity, authorization and a service supervisor for that deployment. Check how each enabled transport reports worker start and exit, and display **Unknown** wherever there is no reliable observation. [Console request validation](../../../../../scripts/harness_console/web.py) · [Stack health and process checks](../../../../../scripts/harness_stack.py)
