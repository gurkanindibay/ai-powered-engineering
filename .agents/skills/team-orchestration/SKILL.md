---
name: team-orchestration
description: Plan and run a durable software engineering harness with Product Owner, Business Analyst, Backend Developer, Frontend Developer and Tester roles, GitHub issue prioritization, capability-validated model routing and isolated verification.
---

# Team orchestration

Use `scripts/development_harness.py` for persistent runs. The architecture and supported deployment boundaries are documented in `apps/development-time/SitePulse/docs/engineering-process/engineering-harness.md`. Use `scripts/team_orchestrator.py` only for compatible planning; it no longer emits unvalidated T3 payloads or assumes model availability.

## Roles and routing

The Coordinator is the engineering manager for each run. It converts the accepted objective into an ordered work plan for the harness roles, calls out dependencies, handoff checkpoints and escalation risks, and keeps recommendations within accepted scope. The controller remains responsible for sequential dispatch, status tracking, integration and trusted verification; the Coordinator cannot create or reorder stages dynamically. Include `coordinator` first in `--roles` when a run needs that planning pass.

The default responsibilities are Product Owner (scope/criteria), Business Analyst (domain/contracts), Backend Developer, Frontend Developer and independent Tester. High/critical work adds Architect. Select backend/frontend scope to omit unnecessary implementation roles; low-risk mechanical work can use Developer + Tester.

For Product Owner triage before a run, use the [GitHub triage workflow](references/product-owner-triage.md) to score issues and recommend or apply priority labels. During an existing run, the Product Owner defines the scope and acceptance criteria for the accepted objective.

Risk floors cannot be lowered by `--complexity`: financial/concurrency/destructive persistence is CRITICAL; auth/schema/cross-service/broad changes are HIGH; routine API/UI behavior is MEDIUM. File-count estimates are secondary. The capability registry supplies eligible model identities, options, role/tier benchmark qualifications and decimal pricing. The harness refreshes live capabilities before dispatch and does not silently substitute a requested target.

## Workflow

1. Read project rules and accepted requirements. Use the existing Graphify graph and project gate tools.
2. Plan with `python3 scripts/development_harness.py --json plan --task "..."`. Planning without capabilities leaves model targets unresolved.
3. Configure an operator-owned policy, digest-pinned toolchain/bridge image and model registry. Never put credentials in policy, prompts, images or source files. The gateway proxy owns credentials and quotas.
4. Create from an explicit committed revision with `create --repository PATH --revision REV --policy POLICY --task "..."`. Dirty user edits are excluded; never clean or reset the user's checkout.
5. Use `step RUN_ID` or `run RUN_ID`. Role artifacts and input hashes are validated. Sequential implementation integrates into an owned candidate; trusted gates run on disposable copies of the exact final candidate.
6. Inspect `status`, `events` and `audit`. `cancel` stops owned work; `recover` reconciles expired attempts and blocks interrupted work without resetting budgets. Failure evidence and source are retained for inspection.
7. READY_FOR_REVIEW requires independent tester criteria and passing final gates. Merge/release remains a separate authorized action.

Gate failures trigger bounded developer repairs followed by another tester review and complete gate run. Two unsuccessful repairs request a higher eligible tier while preserving explicit target constraints. Environment/model/configuration failures block; they are not disguised as code repairs. Unknown usage retains its full reservation.

## GitHub handoff after verification

Use a host-native event watch when available. Use `scripts/pr_review_watch.py` as a detached background process only when the host has verified process-exit wake integration. Otherwise invoke it as an awaited foreground tool call and keep it attached to the active turn until it emits JSON; do not detach it, end the turn, or poll it with model timers. Hosts that cannot keep an awaited call pending until process exit must use a native event watch or wait for explicit user continuation. Authors use `--author-pr N --snapshot` followed by `--author-pr N --after FILE --json`. Reviewers use `--json` and carry forward `--seen N@SHA:CI` and `--seen-activity CURSOR` for handled items. The [author](../../rules/pr-author-followup.md) and [reviewer](../../rules/pr-reviewer-polling.md) rules govern the next action, acknowledgement and cleanup.

## Verification

- `python3 -m unittest discover -s tests/engineering_harness -v`
- Build `tests/engineering_harness/Dockerfile`, set `HARNESS_DOCKER_IMAGE` to its image digest, then rerun the suite for actual container isolation and protocol tests. Without the variable those tests are explicitly skipped.
- `python3 scripts/development_harness.py --json evaluate --cases config/engineering-harness/routing-cases.json`
- Run the existing project suites required by AGENTS.md. Fixture agents test the controller; they are not evidence of live model quality or cost savings.

## Running role agents as T3 child sessions

Inside T3 Code, role agents run as T3 children on separate models chosen by the harness. You are the transport; the harness decides.

1. Call `orchestrator_capabilities` (no `search`) and write its JSON to a private file, e.g. `catalog.json`. Refresh it if a dispatch reports no eligible target.
2. `plan --task "..." --t3-catalog catalog.json` to show per-role models; `create ... --t3-catalog catalog.json` from a committed revision.
3. Loop until the status is terminal:
   - `--json t3-dispatch RUN_ID --catalog catalog.json`. If it returns `delegate_task`, call `delegate_task` with exactly those arguments. Do not change the target, add context or rewrite the prompt.
   - Write the child's final message verbatim to a file and run `--json t3-submit RUN_ID ATTEMPT_ID --output FILE`.
   - Coordinator handover payloads (`python3 scripts/harness_coordinator.py t3-pending --json`, files under `.agents/local/dispatch/t3/`) are a different queue: after `delegate_task` succeeds for one, you MUST run `python3 scripts/harness_coordinator.py t3-ack <dispatch-id> --thread <child-thread-id>`. The ack moves the issue claim to the child; without it the coordinator re-routes the handover to a headless CLI or a pickup brief after `t3_accept_timeout` (15 min), and a late ack is rejected. The child already exists by then, so when `t3-ack` is rejected or fails (including a failed claim transfer), `task_cancel` the child you just started.
   - A `status` without `delegate_task` is the post-gate result: continue on `QUEUED`/`REPAIRING`, stop on `READY_FOR_REVIEW`, `BLOCKED`, `CANCELLED`, `TIMED_OUT`.
4. If a child times out, errors or asks a question, do not answer for it. `cancel` the run, `task_cancel` the child and report to the user.

Rules: one child at a time per run. Never edit the candidate checkout yourself or hand-write a result block. A blocked run is reported, not retried with a different model. Model routing comes from `config/engineering-harness/t3-registry.json` plus policy `preferences` (`provider` is the T3 `providerInstanceId`).
