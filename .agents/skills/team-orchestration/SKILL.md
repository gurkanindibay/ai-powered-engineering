---
name: team-orchestration
description: Plan and run a durable software engineering harness with Product Owner, Business Analyst, Backend Developer, Frontend Developer and Tester roles, GitHub issue prioritization, capability-validated model routing and isolated verification.
---

# Team orchestration

Use `scripts/development_harness.py` for persistent runs (architecture/boundaries: `apps/development-time/SitePulse/docs/engineering-process/engineering-harness.md`). Use `scripts/team_orchestrator.py` only for compatible planning.

## Roles, routing & risk floors

- **Coordinator** (`coordinator` first in `--roles` when needed): converts the accepted objective into an ordered work plan with dependencies, handoff checkpoints, and escalation risks. The controller owns sequential dispatch, status, integration, and trusted verification; Coordinator cannot dynamically reorder/create stages.
- **Default roles**: Product Owner (scope/AC; pre-run GitHub triage via [product-owner-triage.md](references/product-owner-triage.md)), Business Analyst (domain/contracts), Backend Developer, Frontend Developer, independent Tester; High/Critical adds Architect. Narrow to backend/frontend or Developer + Tester for low-risk mechanical work.
- **Risk floors** (cannot be lowered by `--complexity`): `CRITICAL` (financial/concurrency/destructive persistence), `HIGH` (auth/schema/cross-service/broad), `MEDIUM` (routine API/UI). Live capabilities are refreshed before dispatch; explicit targets are never silently substituted.

## CLI workflow

1. Read project rules, accepted specs, and Graphify graph.
2. Plan: `python3 scripts/development_harness.py --json plan --task "..."` (unresolved targets without capabilities).
3. Configure operator-owned policy, digest-pinned toolchain/bridge image, and model registry (never put credentials in policy/prompts/images/source; gateway proxy owns credentials/quotas).
4. Create from explicit committed revision: `create --repository PATH --revision REV --policy POLICY --task "..."` (excludes dirty edits; never clean/reset user checkout).
5. Advance with `step RUN_ID` or `run RUN_ID` (validates artifacts/input hashes; trusted gates run on disposable copies of the exact final candidate).
6. Inspect with `status`, `events`, `audit`; manage with `cancel` and `recover` (reconciles expired attempts without resetting budgets; retains evidence).
7. `READY_FOR_REVIEW` requires independent tester criteria and passing final gates. Merge/release is a separate authorized action.
8. **Repairs**: gate failures trigger bounded developer repairs + tester re-review + full gate run; two failed repairs escalate to a higher eligible tier (preserving target constraints). Environment/model/config failures block rather than masquerading as code repairs. Unknown usage retains full reservation.

## Running role agents as T3 child sessions

Inside T3 Code, the harness chooses models and you act as transport:

1. Call `orchestrator_capabilities` (no `search`), save JSON to a private `catalog.json` (refresh if dispatch reports no eligible target).
2. `plan --task "..." --t3-catalog catalog.json`, then `create ... --t3-catalog catalog.json` from a committed revision.
3. Loop until terminal (`READY_FOR_REVIEW`, `BLOCKED`, `CANCELLED`, `TIMED_OUT`; continue on `QUEUED`/`REPAIRING`):
   - Run `--json t3-dispatch RUN_ID --catalog catalog.json`; if it returns `delegate_task`, call `delegate_task` with those exact arguments (never alter target, context, or prompt).
   - Write the child's final message verbatim to a file and run `--json t3-submit RUN_ID ATTEMPT_ID --output FILE`.
   - **Coordinator handovers** (`python3 scripts/harness_coordinator.py t3-pending --json`, `.agents/local/dispatch/t3/`) are a separate queue: after `delegate_task` succeeds, you MUST run `python3 scripts/harness_coordinator.py t3-ack <dispatch-id> --thread <child-thread-id>` to transfer the claim before `t3_accept_timeout` (15 min); if `t3-ack` fails/is rejected, immediately `task_cancel` the child.
4. On child timeout, error, or question: never answer for it—`cancel` the run, `task_cancel` the child, and report to the user.

**Invariants**: one child at a time per run; never edit the candidate checkout or hand-write result blocks; never retry a `BLOCKED` run with another model. Routing uses `config/engineering-harness/t3-registry.json` + policy `preferences`.

## GitHub handoff & verification

- Follow [pr-author-followup.md](../../rules/pr-author-followup.md) and [pr-reviewer-polling.md](../../rules/pr-reviewer-polling.md) for event-driven PR watching (host-native watch preferred, else awaited foreground `pr_review_watch.py` unless exit wake is verified), review rounds, and cleanup.
- Verify harness changes:
  - `python3 -m unittest discover -s tests/engineering_harness -v` (set `HARNESS_DOCKER_IMAGE` to built `tests/engineering_harness/Dockerfile` digest for live container isolation tests)
  - `python3 scripts/development_harness.py --json evaluate --cases config/engineering-harness/routing-cases.json`
  - Run required project suites per `AGENTS.md` (fixture agents test the controller, not live model quality).
