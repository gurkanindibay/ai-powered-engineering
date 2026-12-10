#!/usr/bin/env python3
"""0-token coordinator daemon for reviewer-coordinated auto-handover (Phase 4).

Routine handovers are machine work: validate the checkpoint, transfer the claim,
pick the next healthy qualified provider and dispatch it. None of that needs an
LLM, so this CLI does it deterministically and only *escalates to* the reviewer
when a human decision is actually needed.

Commands
    heartbeat     record/refresh this session's lease (.agents/local/sessions/)
    status        snapshot of leases, pending handovers, escalations and provider health
    handover      capture (or reuse) a checkpoint, transfer the claim and dispatch
    recover       Layer-3 watchdog: snapshot expired/dirty workers, never delete work
    provider-failed  mark a provider THROTTLED/EXHAUSTED after a hard 429
    serve         the daemon loop: watchdog pass, then dispatch pending checkpoints
    simulate      evaluate the shipped synthetic 429/context/thrash scenarios

A dispatch is one of three transports:
    t3       queue a t3-dispatch payload (needs task_cancel of the outgoing child first)
    cli      spawn a headless CLI in a fresh worktree, wrapped by handover capture
    pickup   write a ready-to-paste brief for an interactive IDE/Desktop session

Nothing is spawned with ``--dry-run``; the plan is still written to stdout in
``--json`` form. Every live action is also recorded under
``.agents/local/coordinator/`` so a later run can see what already happened.

Usage:
    python3 scripts/harness_coordinator.py heartbeat --harness t3 --session "$AGENT_SESSION_ID" \\
        --model deepseek-flash --issue 549 --worktree "$PWD"
    python3 scripts/harness_coordinator.py status --json
    python3 scripts/harness_coordinator.py handover --issue 549 --reason context_ceiling \\
        --from-harness t3 --from-session ses_abc --from-provider claudeAgent --dry-run
    python3 scripts/harness_coordinator.py recover --dry-run --t3-db .agents/local/runs.sqlite3
    python3 scripts/harness_coordinator.py serve --once --json
    python3 scripts/harness_coordinator.py simulate --cases config/engineering-harness/coordinator-scenarios.json

Exit codes: 0 done, 1 parked/escalated (a reviewer or operator decision is due),
2 usage or configuration error.
"""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
from typing import Any
import uuid

REPO_ROOT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from scripts.engineering_harness import coordinator, leases  # noqa: E402
from scripts.engineering_harness.routing import HarnessError  # noqa: E402


def local_root(explicit: str | None = None) -> Path:
    if explicit:
        return Path(explicit).resolve()
    return leases.default_root().parent


def load_health(args: argparse.Namespace) -> dict:
    if getattr(args, "health_file", None):
        try:
            return json.loads(Path(args.health_file).read_text(encoding="utf-8"))
        except (OSError, ValueError) as exc:
            raise coordinator.CoordinatorError(f"cannot read health file {args.health_file}: {exc}") from exc
    from scripts.token_tracker.probe import apply_probe_results

    local = local_root(getattr(args, "state_root", None))
    probe_cache = local / "probe_cache.json"
    ledger = Path(getattr(args, "ledger", None) or (local / "token_ledger.sqlite3"))
    console_db = local / "harness_console.sqlite3"
    if console_db.is_file():
        from scripts.harness_console.service import ConsoleService

        svc = ConsoleService(local_root=local, console_db=console_db, ledger_db=ledger, offline=True)
        try:
            return apply_probe_results(svc.provider_health(), cache_path=probe_cache)
        finally:
            svc.close()
    if not ledger.is_file():
        return apply_probe_results({"status": "HEALTHY", "providers": {}}, cache_path=probe_cache)
    from scripts.token_tracker.ledger import TokenLedger

    return apply_probe_results(TokenLedger(ledger).get_health(), cache_path=probe_cache)


def load_catalog(args: argparse.Namespace) -> dict | None:
    path = getattr(args, "t3_catalog", None)
    if not path:
        return None
    try:
        return json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        raise coordinator.CoordinatorError(f"cannot read T3 catalog {path}: {exc}") from exc


def repo_slug() -> str:
    """owner/name for the current checkout, read through `gh` (same as issue_claim)."""
    done = subprocess.run(["gh", "repo", "view", "--json", "nameWithOwner", "--jq", ".nameWithOwner"],
                          capture_output=True, text=True, check=False)
    if done.returncode != 0:
        raise coordinator.CoordinatorError(f"gh repo view failed: {done.stderr.strip()[:300]}")
    return done.stdout.strip()


def gh_runner(argv: list[str]) -> str:
    done = subprocess.run(["gh", *argv], capture_output=True, text=True, check=False)
    if done.returncode != 0:
        raise coordinator.CoordinatorError(f"gh {' '.join(argv[:3])} failed: "
                                          f"{(done.stderr or done.stdout).strip()[:300]}")
    return done.stdout


def run_issue_claim(args: list[str], repo: Path) -> dict:
    done = subprocess.run([sys.executable, str(REPO_ROOT / "scripts" / "issue_claim.py"), *args, "--json"],
                          cwd=str(repo), capture_output=True, text=True, check=False)
    try:
        payload = json.loads(done.stdout or "{}")
    except ValueError:
        payload = {"ok": False, "error": (done.stdout or done.stderr).strip()}
    if done.returncode != 0:
        payload.setdefault("ok", False)
    return payload


def checkpoint(args: argparse.Namespace, signal: coordinator.Signal, local: Path) -> tuple[dict, Path]:
    """Capture or export the checkpoint deterministically."""
    from scripts import handover as handover_tool

    if args.envelope:
        path = Path(args.envelope).resolve()
        envelope, errors = handover_tool.validate_file(path)
        if errors or envelope is None:
            raise coordinator.CoordinatorError(f"invalid handover envelope: {'; '.join(errors)}")
        return envelope, path
    if args.candidate:
        if not args.child_cancelled:
            raise coordinator.CoordinatorError(
                "T3 candidate export requires --child-cancelled after task_cancel; a zombie child must "
                "not share the candidate checkout")
        result = handover_tool.export_t3(handover_tool.ExportOptions(
            candidate=Path(args.candidate).resolve(), branch=args.branch or "",
            issue=signal.issue, pr=signal.pr, repo=Path(args.repo).resolve(),
            provider=signal.from_provider, harness=signal.from_harness, model=args.from_model,
            agent_name=args.agent_name, session_id=signal.from_session,
            risk_tier=signal.tier, role=signal.role,
            completed=args.completed, remaining=args.remaining, decisions=args.decisions,
            key_pointers=args.key_pointers, thread_id=args.t3_thread, child_id=args.t3_child,
            child_cancelled=args.child_cancelled, push=not args.no_push,
            root=local / "handovers"))
        return result["envelope"], Path(result["path"])
    result = handover_tool.capture(Path(args.worktree or ".").resolve(), handover_tool.CaptureOptions(
        issue=signal.issue, reason=signal.reason, pr=signal.pr,
        provider=signal.from_provider, harness=signal.from_harness, model=args.from_model,
        agent_name=args.agent_name, session_id=signal.from_session,
        risk_tier=signal.tier, role=signal.role, excluded_providers=list(signal.excluded_providers),
        completed=args.completed, remaining=args.remaining, decisions=args.decisions,
        key_pointers=args.key_pointers, verify_command=args.verify_command,
        verify_status=args.verify_status, verify_summary=args.verify_summary,
        base=args.base, push=not args.no_push, root=local / "handovers"))
    return result["envelope"], Path(result["path"])


def handover(args: argparse.Namespace) -> int:
    signal = coordinator.with_quota_exclusion(coordinator.Signal(
        issue=args.issue, reason=args.reason, role=args.role, tier=args.tier,
        from_provider=args.from_provider, from_harness=args.from_harness,
        from_session=args.from_session, excluded_providers=tuple(args.excluded_provider or ()),
        pr=args.pr, worktree=str(Path(args.worktree or ".").resolve()),
        failed_repairs=args.failed_repairs,
    ).validate())
    local = local_root(args.state_root)
    repo = Path(args.repo).resolve()
    health = load_health(args)
    catalog = load_catalog(args)
    registry = coordinator.load_registry(Path(args.registry))

    if not args.envelope and not args.dry_run:
        envelope, path = checkpoint(args, signal, local)
    elif args.envelope:
        envelope, path = checkpoint(args, signal, local)
    else:  # dry run without a checkpoint: a minimal preview envelope is not written
        envelope = {"handover_id": f"ho-{signal.issue}-000", "reason": signal.reason,
                    "git_state": {"issue": signal.issue, "pr": signal.pr, "branch": args.branch or "",
                                  "worktree_path": str(Path(args.worktree or ".").resolve())}}
        path = None

    if not args.dry_run and not args.no_transfer and (
            signal.from_harness in ("", "unknown") or signal.from_session in ("", "unknown")):
        raise coordinator.CoordinatorError(
            "a live transfer needs --from-harness and --from-session "
            "(use --dry-run or --no-transfer to plan without transferring)")

    labels: list[str] = []
    if not args.offline:
        from scripts import issue_claim as claim_tool

        labels = claim_tool.read_labels(gh_runner, repo_slug(), signal.issue)
    count = claim_tool_handover_count(labels) if labels else 0
    if args.handover_count is not None:
        count = args.handover_count

    targets = coordinator.targets_from_registry(registry, catalog, health,
                                                coordinator.load_launchers(Path(args.launchers)))
    decision = coordinator.decide(signal, targets=targets, health=health, handover_count=count,
                                  transport=args.transport, available_t3=(
                                      None if catalog is None else
                                      {p.get("providerInstanceId") for p in catalog.get("providers", [])
                                       if p.get("canRunChildTask")}))
    record = execute(signal, envelope, path, decision, args, local, repo)
    if args.json:
        print(json.dumps(record, indent=2, sort_keys=True))
    else:
        print(f"#{signal.issue}: {decision.action} ({decision.reason})")
        if decision.target:
            print(f"  target: {decision.target.get('model')} via {decision.transport}")
        if decision.escalation:
            print(f"  escalation: {decision.escalation['reason']} -> reviewer")
        if record.get("dispatch"):
            print(f"  dispatch: {record['dispatch'].get('status')} "
                  f"{record['dispatch'].get('pickup_path') or record['dispatch'].get('payload_path') or ''}".rstrip())
    if decision.action == "park" or record["status"] in ("transfer_failed", "preflight_failed", "failed"):
        return 1
    return 0


def execute(signal: coordinator.Signal, envelope: dict, path: Path | None,
            decision: coordinator.Decision, args: argparse.Namespace,
            local: Path, repo: Path) -> dict:
    """Transfer and dispatch one decision; shared by `handover` and the daemon loop."""
    options = coordinator.DispatchOptions(
        root=local, repo=repo, worktree=Path(args.worktree).resolve() if args.worktree else None,
        branch=args.branch, pr=signal.pr, envelope_path=path, dry_run=args.dry_run,
        launchers=coordinator.load_launchers(Path(args.launchers)),
        incoming_harness=args.to_harness, incoming_session=args.to_session,
        spawn_timeout=args.spawn_timeout,
        ledger=Path(args.ledger).resolve() if getattr(args, "ledger", None) else None,
        steering_notes=tuple(getattr(args, "_steering_notes", ()) or ()),
        accept_timeout=coordinator.t3_accept_timeout(getattr(args, "_registry", None)))
    record: dict[str, Any] = {"decision": decision.to_dict(),
                              "envelope_path": str(path) if path else None}
    if decision.action == "park":
        record["status"] = "parked"
    else:
        record["status"] = "dry_run" if args.dry_run else "dispatched"
        identity = coordinator.incoming_identity(decision, envelope["handover_id"], options)
        if decision.transport in ("cli", "copilot_cli") and not args.dry_run:
            # Preflight before transfer: a missing branch or unusable worktree must
            # not move the claim to a session that cannot start.
            options.worktree = incoming_worktree(args, envelope, local, create=False)
            record["incoming_worktree"] = str(options.worktree)
            failure = coordinator.preflight_cli(decision, options)
            if failure:
                record["status"] = "preflight_failed"
                record["escalation"] = coordinator.escalation(
                    coordinator.DISPATCH_FAILED,
                    f"{envelope['handover_id']}: the {decision.transport} replacement "
                    f"({identity['model']}) cannot start, so the claim was not moved: {failure}."
                    + RETRY_SENTENCE,
                    issue=signal.issue, pr=signal.pr, handover_id=envelope["handover_id"])
                coordinator.write_escalation(local, record["escalation"], key=envelope["handover_id"])
                return record
        # Transfer before creating a worktree: a failed transfer must not leave a
        # coordinator-owned worktree behind for the retry to trip over.
        transfer_args = ["transfer", str(signal.issue), "--harness", signal.from_harness,
                         "--session", signal.from_session, "--to-harness", identity["harness"],
                         "--to-session", identity["session"], "--to-model", identity["model"]]
        if signal.pr:
            transfer_args += ["--pr", str(signal.pr)]
        if decision.transport == "t3":
            # Nobody works on a t3 payload until an orchestrator acknowledges it, so the
            # claim moves on `t3-ack` (the payload carries the argv), not now.
            if not args.no_transfer:
                options.claim_transfer = tuple(transfer_args)
                record["transfer"] = {"ok": True, "deferred": "t3-ack"}
        elif not args.dry_run and not args.no_transfer:
            transferred = run_issue_claim(transfer_args, repo)
            record["transfer"] = transferred
            if not transferred.get("ok"):
                record["status"] = "transfer_failed"
        if record["status"] in ("dispatched", "dry_run") and decision.transport in ("cli", "copilot_cli") \
                and not args.dry_run:
            options.worktree = incoming_worktree(args, envelope, local, create=True)
            record["incoming_worktree"] = str(options.worktree)
        if record["status"] in ("dispatched", "dry_run") and (
                not args.dry_run or bool(envelope.get("checksum_sha256"))):
            record["dispatch"] = coordinator.dispatch(decision, envelope, options)
            if record["dispatch"].get("status") == "failed":
                record["status"] = "failed"
                detail = (
                    f"{envelope['handover_id']} was transferred to {identity['harness']}/"
                    f"{identity['session']} but the {decision.transport} dispatch failed; the claim is "
                    "now held by a session that never ran. Re-run with a working transport, or release "
                    f"it: `python3 scripts/issue_claim.py release {signal.issue} --harness "
                    f"{identity['harness']} --session {identity['session']}"
                    + (f" --pr {signal.pr}" if signal.pr else "") + "`." + RETRY_SENTENCE)
                escalation = coordinator.escalation(coordinator.DISPATCH_FAILED, detail,
                                                    issue=signal.issue, pr=signal.pr,
                                                    handover_id=envelope["handover_id"])
                record["escalation"] = escalation
                if not args.dry_run:
                    coordinator.write_escalation(local, escalation, key=envelope["handover_id"])
    if decision.escalation is not None and not args.dry_run:
        key = decision.escalation.get("handover_id") or f"issue-{signal.issue}"
        coordinator.write_escalation(local, decision.escalation, key=str(key))
    return record


def claim_tool_handover_count(labels: list[str]) -> int:
    from scripts import issue_claim as claim_tool

    return claim_tool.handover_count(labels)


def incoming_worktree(args: argparse.Namespace, envelope: dict, local: Path,
                      create: bool = True) -> Path:
    """The isolated worktree an auto-spawned CLI worker runs in.

    ``create=False`` is the pre-transfer check: it verifies the branch exists and
    that an existing path is a reusable coordinator worktree, without creating
    anything. The claim is therefore never transferred for a dispatch that cannot
    start. Idempotent across daemon passes: a worktree this coordinator created is
    reused only when it is clean and still at the branch tip.
    """
    if args.incoming_worktree:
        path = Path(args.incoming_worktree).resolve()
        if not path.is_dir():
            raise coordinator.CoordinatorError(f"--incoming-worktree does not exist: {path}")
        return path
    branch = args.branch or envelope["git_state"]["branch"]
    if not branch or branch == "(detached)":
        raise coordinator.CoordinatorError(
            "a CLI dispatch needs --branch (or a branch in the envelope) for its fresh worktree")
    repo = Path(args.repo).resolve()
    path = local / "coordinator" / "worktrees" / envelope["handover_id"]
    tip = subprocess.run(["git", "-C", str(repo), "rev-parse", "--verify", f"{branch}^{{commit}}"],
                         capture_output=True, text=True, check=False)
    if tip.returncode != 0:
        raise coordinator.CoordinatorError(
            f"branch {branch} does not exist in {repo}; push the draft branch before dispatching a CLI")
    if path.exists():
        def git(*argv: str) -> subprocess.CompletedProcess[str]:
            return subprocess.run(["git", "-C", str(path), *argv], capture_output=True, text=True,
                                  check=False)

        head = git("rev-parse", "HEAD")
        dirty = git("status", "--porcelain")
        if head.returncode == 0 and dirty.returncode == 0 and not dirty.stdout.strip() \
                and head.stdout.strip() == tip.stdout.strip():
            return path
        raise coordinator.CoordinatorError(
            f"coordinator worktree {path} exists but is not clean at {branch}; refusing to reuse it "
            "(inspect or remove it by hand after preserving any work)")
    if not create:
        return path
    return coordinator.prepare_worktree(repo, branch, path)


def pending_signal(envelope: dict) -> coordinator.Signal:
    """Rebuild the outgoing identity from a stored envelope."""
    origin, constraints, state = envelope["from"], envelope["target_constraints"], envelope["git_state"]
    return coordinator.with_quota_exclusion(coordinator.Signal(
        issue=state["issue"], reason=envelope["reason"], role=constraints["role"],
        tier=constraints["risk_tier"], from_provider=origin["provider"],
        from_harness=origin["harness"], from_session=origin["session_id"] or "unknown",
        excluded_providers=tuple(constraints["excluded_providers"]), pr=state["pr"],
        worktree=state["worktree_path"] or ".").validate())


def pending_label_issues() -> list[int]:
    """Open issues labeled `handover:pending` (the GitHub side of the signal)."""
    out = gh_runner(["issue", "list", "--label", "handover:pending", "--state", "open",
                     "--json", "number", "--limit", "50"])
    return [int(item["number"]) for item in json.loads(out or "[]") if isinstance(item, dict)]


def _open_console_store(local: Path):
    console_db = local / "harness_console.sqlite3"
    if not console_db.is_file():
        return None
    from scripts.harness_console.store import ConsoleStore

    return ConsoleStore(console_db)


def _ack_console_commands(local: Path, *, dry_run: bool) -> list[dict]:
    if dry_run:
        return []
    cstore = _open_console_store(local)
    if cstore is None:
        return []
    acked = []
    try:
        for cmd in cstore.list_commands(limit=100, unacked_only=True):
            if cmd["command"] in ("pause", "resume", "set_budget", "mark_status", "set_gate", "approve", "unpin"):
                acked.append(cstore.acknowledge(cmd["command_id"], status="applied", result={"observed_by": "coordinator"}))
    finally:
        cstore.close()
    return acked


# Operators re-arm a terminal failed/invalid item by deleting its parked record.
RETRY_SENTENCE = " To retry after fixing it, delete `.agents/local/coordinator/parked/<id>.json`."


def handle_pending(item: dict, *, args: argparse.Namespace, local: Path, repo: Path,
                   registry: dict, launchers: dict, health: dict,
                   catalog: dict | None) -> tuple[dict, int]:
    """Decide and dispatch one pending envelope; returns (record, escalation count)."""
    from scripts import handover as handover_tool
    from scripts.engineering_harness.routing import canonical_provider

    if item.get("errors") or "handover_id" not in item:
        if not args.dry_run:
            coordinator.record_parked(local, Path(item.get("path", "")).stem, "invalid_checkpoint")
        return {"envelope": item.get("handover_id"), "status": "invalid_checkpoint"}, 1
    envelope, errors = handover_tool.validate_file(Path(item["path"]))
    if envelope is None or errors:
        escalation = coordinator.escalation(
            coordinator.INVALID_CHECKPOINT,
            f"{item.get('handover_id')} failed envelope validation: {'; '.join(errors)}."
            + RETRY_SENTENCE)
        if not args.dry_run:
            coordinator.write_escalation(local, escalation, key=str(item.get("handover_id")))
            coordinator.record_parked(local, str(item.get("handover_id")), "invalid_checkpoint")
        return {"envelope": item.get("handover_id"), "status": "invalid_checkpoint",
                "escalation": escalation}, 1
    signal = pending_signal(envelope)
    if signal.from_session == "unknown":
        escalation = coordinator.escalation(
            coordinator.INVALID_CHECKPOINT,
            f"{envelope['handover_id']} records no outgoing session, so the claim cannot be "
            "transferred safely; a human or the outgoing session must supply it." + RETRY_SENTENCE)
        if not args.dry_run:
            coordinator.write_escalation(local, escalation, key=envelope["handover_id"])
            coordinator.record_parked(local, envelope["handover_id"], "invalid_checkpoint")
        return {"envelope": envelope["handover_id"], "status": "invalid_checkpoint",
                "escalation": escalation}, 1

    cstore = _open_console_store(local)
    steering_rows: list[dict] = []
    pin_target: str | None = None
    try:
        if cstore is not None:
            pause = cstore.is_paused(issue=signal.issue)
            if pause is not None:
                return {"envelope": envelope["handover_id"], "issue": signal.issue,
                        "status": "paused", "pause": pause}, 0
            if cstore.gate_requires_approval(signal.tier) and not cstore.is_approved(
                    issue=signal.issue, handover_id=envelope["handover_id"]):
                return {"envelope": envelope["handover_id"], "issue": signal.issue,
                        "status": "awaiting_approval", "tier": signal.tier}, 0
            pin = cstore.get_pin(issue=signal.issue)
            if pin:
                pin_target = str(pin["provider"]).strip().lower()
            steering_rows = cstore.pending_steering(issue=signal.issue)
    finally:
        if cstore is not None:
            cstore.close()

    labels: list[str] = []
    if not args.offline:
        from scripts import issue_claim as claim_tool

        labels = claim_tool.read_labels(gh_runner, repo_slug(), signal.issue)
    count = claim_tool_handover_count(labels) if labels else 0
    targets = coordinator.targets_from_registry(registry, catalog, health, launchers)
    if cstore_check := _open_console_store(local):
        try:
            targets = [t for t in targets if cstore_check.is_paused(provider=canonical_provider(t)) is None]
        finally:
            cstore_check.close()
    if pin_target:
        targets = [
            t for t in targets
            if str(t.get("provider", "")).lower() == pin_target or canonical_provider(t) == pin_target
        ]
    decision = coordinator.decide(
        signal, targets=targets,
        health=health, handover_count=count, transport="auto",
        available_t3=(None if catalog is None else
                      {p.get("providerInstanceId") for p in catalog.get("providers", [])
                       if p.get("canRunChildTask")}))
    args._steering_notes = tuple(r["note"] for r in steering_rows)
    try:
        record = execute(signal, envelope, Path(item["path"]), decision, args, local, repo)
    finally:
        args._steering_notes = ()
    if not args.dry_run and record.get("status") in ("dispatched", "completed"):
        cstore_ack = _open_console_store(local)
        if cstore_ack is not None:
            try:
                if steering_rows:
                    cstore_ack.mark_steering_consumed([int(r["id"]) for r in steering_rows])
                for cmd in cstore_ack.list_commands(limit=50, unacked_only=True, target_type="issue", target_id=str(signal.issue)):
                    if cmd["command"] in ("handover", "pin", "steer"):
                        cstore_ack.acknowledge(
                            cmd["command_id"],
                            status="applied",
                            result={"handover_id": envelope["handover_id"], "status": record.get("status")},
                        )
            finally:
                cstore_ack.close()
    escalate = decision.action == "park" or record["status"] in ("transfer_failed", "preflight_failed", "failed")
    if escalate and not args.dry_run:
        status = "parked" if decision.action == "park" else str(record["status"])
        coordinator.record_parked(local, envelope["handover_id"], status,
                                  retry=status in ("parked", "transfer_failed"))
    return record, int(escalate)


def capture_exhausted_workers(local: Path, health: dict, *, sessions_root: Path, dry_run: bool = False,
                              capture_fn=None) -> list[dict]:
    """Watchdog step: checkpoint live workers whose provider is EXHAUSTED.

    The envelope (reason ``provider_quota_exhausted``, outgoing provider excluded) lands in
    ``handovers/`` and the normal pending-dispatch step hands it to a healthy provider.
    Work is committed or patched by ``handover.py``, never deleted. The outgoing lease is kept
    and fenced (``handed_over``): ``heartbeat`` refuses it and later passes skip it. A live T3
    attempt is never captured here, because ``task_cancel`` of the child must come first.
    """
    store = leases.LeaseStore(sessions_root)
    store.prune_handed_over()
    actions: list[dict] = []
    for item in coordinator.exhausted_leases(store.all(), health):
        lease, provider = item["lease"], item["provider"]
        entry: dict[str, Any] = {"kind": "provider_quota", "provider": provider,
                                 "status": item["status"], "lease": lease.to_dict()}
        # reset_at is the stable quota-cycle identifier. Some providers don't expose
        # one; in that case dedupe remains session-scoped because polling timestamps
        # would create a new escalation on every coordinator pass.
        cycle = item.get("reset_at") or "no-reset-at"
        key = f"quota-{lease.harness}-{lease.session}-{leases.slug(str(cycle))}"
        if coordinator.is_parked(local, key):  # already escalated; do not repeat every pass
            continue
        worktree = Path(lease.worktree) if lease.worktree else None
        if lease.transport == "interactive":
            detail = (f"Interactive session {lease.harness}/{lease.session} runs on {provider} "
                      f"({item['status']}). The coordinator cannot verify or stop it, so nothing was "
                      "changed. If it is blocked, capture it with `scripts/handover.py capture`.")
            record = coordinator.escalation(coordinator.STALE_LEASE, detail, issue=lease.issue, pr=lease.pr)
            entry.update(action="escalate", escalation=record)
            if not dry_run:
                coordinator.write_escalation(local, record, key=key)
                coordinator.record_parked(local, key, "quota_escalated", retry=False)
            actions.append(entry)
            continue
        if coordinator.is_t3_lease(lease):
            detail = (f"T3 attempt {lease.harness}/{lease.session} runs on {provider} "
                      f"({item['status']}). task_cancel the child first, then export the candidate "
                      "with the handover tool; the coordinator never captures a live T3 attempt.")
            record = coordinator.escalation(coordinator.STALE_LEASE, detail, issue=lease.issue, pr=lease.pr)
            entry.update(action="escalate", escalation=record)
            if not dry_run:
                coordinator.write_escalation(local, record, key=key)
                coordinator.record_parked(local, key, "quota_escalated", retry=False)
            actions.append(entry)
            continue
        if worktree is None or not worktree.is_dir():
            detail = (f"{lease.harness}/{lease.session} runs on {provider} ({item['status']}) but its "
                      f"worktree {lease.worktree or '(unset)'} is not available; nothing was changed.")
            record = coordinator.escalation(coordinator.STALE_LEASE, detail, issue=lease.issue, pr=lease.pr)
            entry.update(action="escalate", escalation=record)
            if not dry_run:
                coordinator.write_escalation(local, record, key=key)
                coordinator.record_parked(local, key, "quota_escalated", retry=False)
            actions.append(entry)
            continue
        if dry_run:
            entry["action"] = "would_capture"
            actions.append(entry)
            continue
        try:
            if capture_fn is not None:
                result = capture_fn(lease=lease, provider=provider, worktree=worktree)
            else:
                from scripts import handover as handover_tool

                result = handover_tool.capture(worktree, handover_tool.CaptureOptions(
                    issue=lease.issue or 0, reason=coordinator.QUOTA_REASON, pr=lease.pr,
                    provider=provider, harness=lease.harness, model=lease.model,
                    agent_name=lease.agent_name, session_id=lease.session,
                    role=lease.role or "developer", excluded_providers=[provider],
                    root=local / "handovers"))
            store.mark_handed_over(lease, result["envelope"]["handover_id"])
            stopped = store.terminate_verified_cli_worker(lease)
            entry.update(action="captured", captured=str(result["path"]), worker_signalled=stopped)
        except Exception as exc:  # preserve the worktree and the lease; report instead
            detail = (f"{lease.harness}/{lease.session} runs on {provider} ({item['status']}) but capture "
                      f"failed: {exc}. The worktree is preserved as-is.")
            record = coordinator.escalation(coordinator.DIRTY_WORKTREE_PRESERVED, detail,
                                            issue=lease.issue, pr=lease.pr)
            entry.update(action="escalate", escalation=record)
            coordinator.write_escalation(local, record, key=key)
            coordinator.record_parked(local, key, "capture_failed", retry=True)  # retried later
        actions.append(entry)
    return actions


def fallback_t3(item: dict, *, args: argparse.Namespace, local: Path, repo: Path, registry: dict,
                launchers: dict, health: dict | None, catalog: dict | None) -> dict:
    """Re-route a t3 payload nobody acknowledged in time (no t3, so cli else pickup).

    The payload is closed (`fallback`) before the new dispatch runs, so a late `t3-ack`
    is rejected and the handover is never worked twice. The claim never left the
    outgoing identity (deferred transfer), so the normal transfer applies to the new target.
    """
    from scripts import handover as handover_tool
    from scripts.engineering_harness.routing import canonical_provider

    dispatch_id = str(item["dispatch_id"])
    payload = json.loads(Path(item["path"]).read_text(encoding="utf-8"))
    envelope, errors = handover_tool.validate_file(Path(payload.get("envelope_path", "")))
    if envelope is None or errors:
        detail = (f"t3 payload {dispatch_id} was not accepted in time but its handover envelope no longer "
                  f"validates ({'; '.join(errors) or 'unreadable'}), so it cannot be re-routed. "
                  "The payload is closed; a human must supply a valid checkpoint.")
        escalation = coordinator.escalation(coordinator.INVALID_CHECKPOINT, detail,
                                            issue=payload.get("issue"), pr=payload.get("pr"),
                                            handover_id=dispatch_id)
        if not args.dry_run:
            coordinator.write_escalation(local, escalation, key=f"{dispatch_id}-t3-timeout")
            coordinator.t3_mark_state(local, dispatch_id, "invalid")
        return {"envelope": dispatch_id, "status": "t3_fallback_invalid", "errors": errors,
                "escalation": escalation}
    signal = pending_signal(envelope)
    targets = coordinator.targets_from_registry(registry, catalog, health, launchers)
    decision, attempts = coordinator.t3_fallback_decision(signal, targets=targets, health=health)
    timeout = int(payload.get("accept_timeout_seconds") or coordinator.t3_accept_timeout(registry))
    minutes = round(timeout / 60)
    if decision is None:
        detail = (f"t3 payload {dispatch_id} for #{signal.issue} was not accepted within {minutes} min "
                  f"and no fallback transport could take it ({'; '.join(attempts)}). It stays queued.")
        escalation = coordinator.escalation(coordinator.T3_ACCEPT_TIMEOUT, detail, issue=signal.issue,
                                            pr=signal.pr, handover_id=dispatch_id)
        if not args.dry_run:
            coordinator.write_escalation(local, escalation, key=f"{dispatch_id}-t3-timeout")
            coordinator.t3_extend_deadline(local, dispatch_id, timeout)
        return {"envelope": dispatch_id, "status": "t3_fallback_parked", "escalation": escalation}
    if args.dry_run:
        return {"envelope": dispatch_id, "status": "t3_fallback_dry_run", "transport": decision.transport}
    coordinator.t3_mark_fallback(local, dispatch_id, to=decision.transport)
    try:
        record = execute(signal, envelope, Path(payload["envelope_path"]), decision, args, local, repo)
    except Exception as exc:
        failure = coordinator.escalation(
            coordinator.DISPATCH_FAILED,
            f"t3 payload {dispatch_id} for #{signal.issue} was closed as fallback, but the "
            f"{decision.transport} re-dispatch raised: {exc}. Nothing is working on the handover; "
            "re-run it with a working transport.", issue=signal.issue, pr=signal.pr,
            handover_id=dispatch_id)
        coordinator.write_escalation(local, failure, key=f"{dispatch_id}-t3-timeout")
        raise
    detail = (f"t3 payload {dispatch_id} for #{signal.issue} was not accepted by a T3 orchestrator within "
              f"{minutes} min, so it was re-routed. Attempts: t3 (queued, unacknowledged); "
              f"{decision.transport} ({canonical_provider(decision.target or {})}) -> "
              f"{record.get('status')}. A late `t3-ack` is rejected.")
    escalation = coordinator.escalation(coordinator.T3_ACCEPT_TIMEOUT, detail, issue=signal.issue,
                                        pr=signal.pr, handover_id=dispatch_id)
    coordinator.write_escalation(local, escalation, key=f"{dispatch_id}-t3-timeout")
    record.update(status="t3_fallback", fallback_transport=decision.transport, escalation=escalation)
    return record


def cmd_t3_pending(args: argparse.Namespace) -> int:
    local = local_root(args.state_root)
    pending = coordinator.t3_pending(local)
    if args.json:
        print(json.dumps({"count": len(pending), "pending": pending}, indent=2, sort_keys=True))
        return 0
    if not pending:
        print("No queued t3 payloads.")
    for item in pending:
        print(f"{item['dispatch_id']} #{item['issue']} age {item['age_seconds']}s, "
              f"fallback in {item['seconds_to_fallback']}s\n  {item['path']}")
    return 0


def cmd_t3_ack(args: argparse.Namespace) -> int:
    local = local_root(args.state_root)
    result = coordinator.t3_ack(local, args.dispatch_id, args.thread,
                                transfer_fn=lambda argv: run_issue_claim(argv, Path(args.repo).resolve()))
    print(json.dumps(result, indent=2, sort_keys=True) if args.json
          else f"{args.dispatch_id}: accepted by thread {args.thread}")
    return 0


def cmd_serve(args: argparse.Namespace) -> int:
    """The 0-token daemon loop: watchdog pass, then dispatch pending checkpoints."""
    from scripts import handover as handover_tool

    local = local_root(args.state_root)
    repo = Path(args.repo).resolve()
    from scripts.harness_console.pr_merge_service import PrMergeServiceManager

    merge_service = PrMergeServiceManager(local, repo)
    catalog = load_catalog(args)
    registry = coordinator.load_registry(Path(args.registry))
    launchers = coordinator.load_launchers(Path(args.launchers))
    args._registry = registry
    passes = 1 if args.once else (args.passes or 0)
    completed = 0
    escalated = 0
    while True:
        completed += 1
        if not args.once and not args.dry_run:
            merge_status = merge_service.status()
            if (
                merge_status.get("status") not in {"starting", "active"}
                and merge_status.get("reason") not in {"stopped by operator", "stopped"}
            ):
                merge_service.start()
        health = load_health(args)
        report = {"counts": {}}
        if not args.no_recover:
            report = coordinator.recover(local, dry_run=args.dry_run, t3_db=args.t3_db,
                                         sessions_root=args.sessions_dir or local / "sessions")
        ci_watchdog_report: dict[str, Any] = {"status": "offline" if args.offline else "not_run"}
        if not args.offline:
            try:
                from scripts import ci_watchdog

                ci_watchdog_report = ci_watchdog.recheck(repo, local, apply=not args.dry_run)
            except Exception as exc:
                # CI observation is independent of issue handovers; an API error
                # must be visible without taking down the persistent coordinator.
                ci_watchdog_report = {"ok": False, "status": "error", "detail": str(exc)[:240]}
        escalated += int(report["counts"].get("escalate", 0))
        quota_actions = capture_exhausted_workers(
            local, health, sessions_root=Path(args.sessions_dir or local / "sessions"),
            dry_run=args.dry_run)
        escalated += sum(1 for a in quota_actions if a["action"] == "escalate")
        report = {**report, "provider_quota": quota_actions, "ci_watchdog": ci_watchdog_report}
        handled: list[dict] = []
        local_pending = coordinator.pending_handovers(local / "handovers", local)
        local_issues = coordinator.known_handover_issues(local / "handovers")
        if not args.offline:
            try:
                for number in pending_label_issues():
                    if number in local_issues:
                        continue
                    escalation = coordinator.escalation(
                        coordinator.INVALID_CHECKPOINT,
                        f"#{number} carries `handover:pending` but no local handover envelope exists; "
                        "the outgoing session must capture one before dispatch.")
                    if not args.dry_run:
                        coordinator.write_escalation(local, escalation, key=f"issue-{number}")
                    handled.append({"issue": number, "status": "invalid_checkpoint",
                                    "escalation": escalation})
                    escalated += 1
            except coordinator.CoordinatorError:
                handled.append({"status": "labels_unavailable"})
        for item in local_pending:
            try:
                record, count_escalations = handle_pending(
                    item, args=args, local=local, repo=repo, registry=registry,
                    launchers=launchers, health=health, catalog=catalog)
            except (coordinator.CoordinatorError, HarnessError, leases.LeaseError, OSError) as exc:
                handover_id = str(item.get("handover_id") or Path(item.get("path", "")).stem)
                escalation = coordinator.escalation(
                    coordinator.INVALID_CHECKPOINT,
                    f"{handover_id} could not be dispatched: {exc}. The daemon continues with the "
                    "remaining handovers; fix the cause and re-run.")
                if not args.dry_run:
                    coordinator.write_escalation(local, escalation, key=handover_id)
                record = {"envelope": handover_id, "status": "error", "error": str(exc),
                          "escalation": escalation}
                count_escalations = 1
            handled.append(record)
            escalated += count_escalations
        for item in coordinator.t3_expired(local):
            try:
                record = fallback_t3(item, args=args, local=local, repo=repo, registry=registry,
                                     launchers=launchers, health=health, catalog=catalog)
            except (coordinator.CoordinatorError, HarnessError, leases.LeaseError, OSError) as exc:
                record = {"envelope": item["dispatch_id"], "status": "error", "error": str(exc)}
            handled.append(record)
            escalated += int(record["status"] in ("t3_fallback", "t3_fallback_parked", "t3_fallback_invalid", "error"))
        _ack_console_commands(local, dry_run=args.dry_run)
        if args.json:
            print(json.dumps({"schema_version": 1, "pass": completed, "recover": report,
                              "handled": handled}, indent=2, sort_keys=True))
        else:
            print(
                f"pass {completed}: watchdog {report['counts']}, "
                f"CI {ci_watchdog_report.get('status', 'unknown')} "
                f"({ci_watchdog_report.get('stuck', 0)} stuck, {ci_watchdog_report.get('rerun', 0)} rerun), "
                f"handled {len(handled)} handover(s)"
            )
        if passes and completed >= passes:
            break
        import time
        time.sleep(args.interval)
    return 1 if escalated else 0


def cmd_heartbeat(args: argparse.Namespace) -> int:
    harness = args.harness or os.environ.get("AGENT_HARNESS")
    session = args.session or os.environ.get("AGENT_SESSION_ID")
    if not harness or not session:
        raise coordinator.CoordinatorError("--harness/--session (or $AGENT_HARNESS/$AGENT_SESSION_ID) are required")
    lease = leases.Lease(
        harness=harness, session=session, model=args.model or os.environ.get("AGENT_MODEL", "unknown"),
        agent_name=args.agent_name, issue=args.issue, pr=args.pr,
        worktree=str(Path(args.worktree).resolve()) if args.worktree else None,
        branch=args.branch, transport=args.transport,
        context_pct=args.context_pct, quota_pct=args.quota_pct, role=args.role,
        ttl_seconds=args.ttl, pid=args.pid if args.pid is not None else None,
        pid_start_ticks=leases.process_start_ticks(args.pid) if args.pid is not None else None,
    ).validate()
    store = leases.LeaseStore(args.sessions_dir or local_root(args.state_root) / "sessions")
    store.ensure_not_fenced(harness, session)
    path = store.write(lease)
    from scripts.token_tracker.probe import touch_probe_activity

    touch_probe_activity(local_root(args.state_root) / "probe_activity.json", active=True, reason="heartbeat")
    payload = {"ok": True, "path": str(path), "lease": lease.to_dict()}
    print(json.dumps(payload, indent=2, sort_keys=True) if args.json else f"lease {path}")
    return 0


def cmd_status(args: argparse.Namespace) -> int:
    local = local_root(args.state_root)
    snapshot = leases.scan(args.sessions_dir or local / "sessions", args.stale_factor)
    pending = coordinator.pending_handovers(local / "handovers", local)
    escalations = []
    directory = local / "coordinator" / "escalations"
    if directory.is_dir():
        for path in sorted(directory.glob("*.json")):
            try:
                escalations.append(json.loads(path.read_text(encoding="utf-8")))
            except (OSError, ValueError):
                continue
    t3_expired = []
    if args.t3_db:
        t3_expired = [lease.__dict__ for lease in leases.t3_leases(args.t3_db)]
    payload = {"schema_version": 1, "local_root": str(local), "leases": snapshot,
               "pending_handovers": pending, "escalations": escalations,
               "providers": load_health(args), "t3_expired": t3_expired}
    if args.json:
        print(json.dumps(payload, indent=2, sort_keys=True))
    else:
        counts = snapshot["counts"]
        print(f"leases: {counts['alive']} alive, {counts['stale']} stale, {counts['expired']} expired")
        print(f"pending handovers: {len(pending)}; escalations: {len(escalations)}; "
              f"T3 expired: {len(t3_expired)}")
        for lease in snapshot["leases"]["expired"]:
            print(f"  expired: {lease['harness']}/{lease['session']} issue {lease.get('issue')}")
    return 0


def cmd_recover(args: argparse.Namespace) -> int:
    local = local_root(args.state_root)
    report = coordinator.recover(local, dry_run=args.dry_run, stale_factor=args.stale_factor,
                                 t3_db=args.t3_db,
                                 sessions_root=args.sessions_dir or local / "sessions")
    if args.json:
        print(json.dumps(report, indent=2, sort_keys=True))
    else:
        print(f"watchdog: {report['counts']}")
        for action in report["actions"]:
            print(f"  {action.get('kind')} {action.get('action')}: "
                  f"{action.get('detail') or action.get('lease', {}).get('session', '')}")
    return 1 if report["counts"].get("escalate") else 0


def cmd_provider_failed(args: argparse.Namespace) -> int:
    from scripts.token_tracker.ledger import TokenLedger

    ledger_path = Path(args.ledger or (local_root(args.state_root) / "token_ledger.sqlite3"))
    ledger = TokenLedger(ledger_path)
    ledger.record_quota_snapshot(provider=args.provider, model_family=args.model_family,
                                 status=args.status, reset_at=args.reset_at,
                                 utilization_pct=args.utilization_pct, source="coordinator")
    print(json.dumps({"ok": True, "provider": args.provider.lower(), "status": args.status.upper(),
                      "reset_at": args.reset_at}, indent=2) if args.json
          else f"{args.provider}: {args.status.upper()}"
          + (f" until {args.reset_at}" if args.reset_at else ""))
    return 0


def cmd_review_activate(args: argparse.Namespace) -> int:
    from scripts import review_dispatcher as rd

    local = local_root(args.state_root)
    state = rd.activate_review_flow(local, reason=args.reason)
    if args.json:
        print(json.dumps(state, indent=2, sort_keys=True))
    else:
        print(f"review/token detection active (last_activity_at={state['last_activity_at']})")
    return 0


def cmd_review_deactivate(args: argparse.Namespace) -> int:
    from scripts import review_dispatcher as rd

    local = local_root(args.state_root)
    state = rd.deactivate_review_flow(local, reason=args.reason)
    if args.json:
        print(json.dumps(state, indent=2, sort_keys=True))
    else:
        print(f"review/token detection stopped ({state['reason']})")
    return 0


def cmd_review_emit(args: argparse.Namespace) -> int:
    from scripts import review_dispatcher as rd

    local = local_root(args.state_root)
    event_path = rd.emit_local_review_event(
        rd.default_events_dir(local),
        pr=args.pr,
        reason=args.reason,
        activity_path=rd.default_activity_path(local),
    )
    out = {"ok": True, "event_path": str(event_path), "pr": args.pr, "reason": args.reason}
    print(json.dumps(out, indent=2, sort_keys=True) if args.json else f"emitted {event_path}")
    return 0


def cmd_review_event(args: argparse.Namespace) -> int:
    from scripts import review_dispatcher as rd

    local = local_root(args.state_root)
    repo = args.repo or repo_slug()
    res = rd.process_review_events(
        repo=repo,
        local_root=local,
        registry=coordinator.load_registry(Path(args.registry)),
        launchers=coordinator.load_launchers(Path(args.launchers)),
        base_health=load_health(args),
        catalog=load_catalog(args),
        pr_number=args.pr,
        transport=args.transport,
        live_probe=not args.no_live_probe,
        force_probe=args.force_probe,
        idle_timeout_seconds=args.idle_timeout,
        activate=True,
        launchers_path=Path(args.launchers),
        dry_run=args.dry_run,
        allow_failed_ci=args.allow_failed_ci,
    )
    if args.json:
        print(json.dumps(res, indent=2, sort_keys=True))
    else:
        print(f"review-event {repo}: ready={res['ready_count']} dispatched={len(res['dispatched'])} parked={res['parked']}")
    return 1 if (res["parked"] or res["failed"]) else 0


def cmd_review_serve(args: argparse.Namespace) -> int:
    from scripts.harness_console.review_service import _exclusive_lock, _pid_start_ticks, _read_json, _review_owner_lock, _write_json
    from scripts.harness_console.store import utc_now_iso

    service_state_path = None
    service_lock_path = None
    owner_context = None
    try:
        from scripts import review_dispatcher as rd

        local = local_root(args.state_root)
        if not args.once:
            service_state_path = Path(args.service_state) if args.service_state else local / "review_service_state.json"
            service_lock_path = Path(args.service_lock) if args.service_lock else local / "review_service.lock"
        if args.repo and Path(args.repo).is_dir():
            raise coordinator.CoordinatorError(
                f"--repo must be a GitHub OWNER/REPO slug, not a directory ({args.repo}); "
                "omit it to resolve the slug from the current checkout"
            )
        repo = args.repo or repo_slug()
        registry = coordinator.load_registry(Path(args.registry))
        launchers = coordinator.load_launchers(Path(args.launchers))
        catalog = load_catalog(args)
        if not args.once:
            owner_path = local / "review_service_owner.lock"
            owner_context = _review_owner_lock(owner_path)
            if not owner_context.__enter__():
                owner_context.__exit__(None, None, None)
                owner_context = None
                service_state_path = None
                service_lock_path = None
                raise RuntimeError("review service is already running for this state root")
            with _exclusive_lock(service_lock_path):
                current = _read_json(service_state_path) or {}
                previous_status = current.get("status")
                current.update({
                    "status": "starting",
                    "pid": os.getpid(),
                    "pid_start_ticks": _pid_start_ticks(os.getpid()),
                    "idle_timeout_seconds": args.idle_timeout,
                })
                if not current.get("operation_id") or previous_status not in {"starting", "active"}:
                    current["operation_id"] = uuid.uuid4().hex
                current.setdefault("requested_at", utc_now_iso())
                _write_json(service_state_path, current)

        def emit(payload: dict) -> None:
            if service_state_path is not None and service_lock_path is not None:
                with _exclusive_lock(service_lock_path):
                    current = _read_json(service_state_path) or {}
                    status = payload.get("status")
                    if status == "active":
                        current.update({"status": "active", "ready_at": payload.get("ready_at"), "listener_url": payload.get("listener_url"), "reason": None})
                    elif status == "stopped_inactive":
                        current.update({"status": "stopped", "stopped_at": utc_now_iso(), "reason": payload.get("reason")})
                    elif status:
                        current.update({"last_status": status, "last_event_at": utc_now_iso(), "last_event": payload})
                    elif payload.get("dispatched") or payload.get("local_events_consumed"):
                        rounds = [
                            {key: item.get(key) for key in (
                                "pr", "head", "ci", "status", "stuck",
                                "verification_attempts", "next_verification_at",
                            )}
                            for item in payload.get("dispatched", [])
                            if isinstance(item, dict)
                        ]
                        summary = {key: payload.get(key) for key in (
                            "pass", "source", "ready_count", "parked", "failed",
                            "stuck", "local_events_consumed",
                        )}
                        summary["rounds"] = rounds
                        current.update({"last_processed_event_at": utc_now_iso(), "last_processed_event": summary})
                    _write_json(service_state_path, current)
            if args.json:
                print(json.dumps(payload, indent=2, sort_keys=True), flush=True)
            elif payload.get("status") == "active":
                print("review service active", flush=True)
            elif payload.get("status") == "stopped_inactive":
                print(f"stopped after inactivity ({payload.get('reason')})", flush=True)
            else:
                print(f"pass {payload['pass']}: ready={payload['ready_count']} parked={payload['parked']}", flush=True)

        return rd.serve_review_events(
            repo=repo,
            local_root=local,
            health_loader=lambda: load_health(args),
            registry=registry,
            launchers=launchers,
            catalog=catalog,
            source=args.source,
            listen_port=args.port,
            recheck_seconds=args.recheck,
            debounce_seconds=args.debounce,
            idle_timeout_seconds=args.idle_timeout,
            activate=args.activate,
            max_passes=args.passes or 0,
            once=args.once,
            transport=args.transport,
            live_probe=not args.no_live_probe,
            launchers_path=Path(args.launchers),
            dry_run=args.dry_run,
            allow_failed_ci=args.allow_failed_ci,
            emit=emit,
        )
    except Exception as exc:
        if service_state_path is not None and service_lock_path is not None:
            with _exclusive_lock(service_lock_path):
                current = _read_json(service_state_path) or {}
                current.update({"status": "failed", "reason": str(exc)[:240], "stopped_at": utc_now_iso()})
                _write_json(service_state_path, current)
        raise
    finally:
        if owner_context is not None:
            owner_context.__exit__(None, None, None)


def cmd_simulate(args: argparse.Namespace) -> int:
    try:
        cases = json.loads(Path(args.cases).read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        raise coordinator.CoordinatorError(f"cannot read scenarios {args.cases}: {exc}") from exc
    result = coordinator.run_simulation(cases, coordinator.load_registry(Path(args.registry)))
    if args.json:
        print(json.dumps(result, indent=2, sort_keys=True))
    else:
        for entry in result["results"]:
            status = "ok" if entry["ok"] else "FAIL"
            print(f"{status:4} {entry['id']}: {entry['actual']['action']} "
                  f"{entry['actual'].get('provider') or entry['actual'].get('escalation') or ''}")
            if not entry["ok"]:
                print(f"     mismatches: {json.dumps(entry['mismatches'])}")
        print(f"{result['passed']} passed, {result['failed']} failed")
    return 0 if result["failed"] == 0 else 1


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)

    def cmd_pr_merge(args: argparse.Namespace) -> int:
        from scripts import pr_merge_coordinator

        forwarded = [args.operation]
        if args.pr is not None:
            forwarded += ["--pr", str(args.pr)]
        if args.apply:
            forwarded.append("--apply")
        if args.json:
            forwarded.append("--json")
        if args.operation == "serve":
            forwarded += ["--interval", str(args.interval)]
        return pr_merge_coordinator.main(forwarded)

    merge = sub.add_parser("pr-merge", help="reconcile approved PRs; dry-run unless --apply")
    merge.add_argument("operation", choices=("once", "serve"))
    merge.add_argument("--pr", type=int, help="inspect one PR instead of listing all open PRs")
    merge.add_argument("--apply", action="store_true", help="squash merge eligible PRs")
    merge.add_argument("--json", action="store_true", help="emit machine-readable JSON")
    merge.add_argument("--interval", type=float, default=60.0, help="serve polling interval seconds")
    merge.set_defaults(func=cmd_pr_merge)

    def common(target: argparse.ArgumentParser, defaults: bool = True) -> None:
        target.add_argument("--json", action="store_true", help="machine-readable output")
        target.add_argument("--state-root", help="local state root (default: main checkout .agents/local)")
        if defaults:
            target.add_argument("--sessions-dir", help="lease directory (default: <state-root>/sessions)")

    hb = sub.add_parser("heartbeat", help="record or refresh this session's lease")
    common(hb)
    hb.add_argument("--harness", help="harness name (default: $AGENT_HARNESS)")
    hb.add_argument("--session", help="session id (default: $AGENT_SESSION_ID)")
    hb.add_argument("--model", help="model id (default: $AGENT_MODEL)")
    hb.add_argument("--agent-name", help="reserved agent name")
    hb.add_argument("--issue", type=int)
    hb.add_argument("--pr", type=int)
    hb.add_argument("--worktree", help="recorded worktree path")
    hb.add_argument("--branch")
    hb.add_argument("--transport", default="cli", help="t3, claude, codex, gemini, copilot, or cli")
    hb.add_argument("--context-pct", help="context used, 0-100 (decimal string)")
    hb.add_argument("--quota-pct", help="quota used, 0-100 (decimal string)")
    hb.add_argument("--ttl", type=int, default=leases.DEFAULT_TTL_SECONDS, help="liveness window in seconds")
    hb.add_argument("--pid", type=int)
    hb.add_argument("--role", help="agent role (developer, tester, reviewer, ...)")
    hb.set_defaults(func=cmd_heartbeat)

    st = sub.add_parser("status", help="snapshot leases, pending handovers, escalations and health")
    common(st)
    st.add_argument("--stale-factor", type=int, default=leases.STALE_FACTOR)
    st.add_argument("--t3-db", help="runs.sqlite3 with T3 attempt leases")
    st.add_argument("--health-file", help="provider_health JSON (default: token ledger)")
    st.add_argument("--ledger", help="token ledger path")
    st.set_defaults(func=cmd_status)

    sv = sub.add_parser("serve", help="run the 0-token daemon loop (watchdog + pending dispatch)")
    common(sv)
    sv.add_argument("--once", action="store_true", help="one pass, then exit")
    sv.add_argument("--passes", type=int, help="number of passes before exit (default: forever)")
    sv.add_argument("--interval", type=float, default=60.0, help="seconds between passes")
    sv.add_argument("--no-recover", action="store_true", help="skip the Layer-3 watchdog")
    sv.add_argument("--t3-db")
    sv.add_argument("--repo", default=".")
    sv.add_argument("--offline", action="store_true", help="do not read GitHub labels")
    sv.add_argument("--no-transfer", action="store_true")
    sv.add_argument("--dry-run", action="store_true")
    sv.add_argument("--registry", default=str(coordinator.t3.DEFAULT_REGISTRY))
    sv.add_argument("--launchers", default=str(coordinator.DEFAULT_LAUNCHERS))
    sv.add_argument("--t3-catalog")
    sv.add_argument("--health-file")
    sv.add_argument("--ledger")
    sv.add_argument("--to-harness")
    sv.add_argument("--to-session")
    sv.add_argument("--branch")
    sv.add_argument("--worktree")
    sv.add_argument("--incoming-worktree")
    sv.add_argument("--spawn-timeout", type=int, default=1800)
    sv.set_defaults(func=cmd_serve)

    ho = sub.add_parser("handover", help="checkpoint, transfer the claim and dispatch")
    common(ho)
    ho.add_argument("--issue", type=int, required=True)
    ho.add_argument("--reason", default="manual")
    ho.add_argument("--role", default="developer")
    ho.add_argument("--tier", default="medium")
    ho.add_argument("--from-provider", default="unknown")
    ho.add_argument("--from-harness", default="unknown")
    ho.add_argument("--from-session", default="unknown")
    ho.add_argument("--from-model", default="unknown")
    ho.add_argument("--agent-name")
    ho.add_argument("--excluded-provider", action="append", help="provider to exclude (repeatable)")
    ho.add_argument("--pr", type=int)
    ho.add_argument("--worktree", help="checkpoint worktree (default: current directory)")
    ho.add_argument("--incoming-worktree",
                    help="existing worktree for the incoming CLI worker (default: fresh detached worktree)")
    ho.add_argument("--branch")
    ho.add_argument("--repo", default=".", help="repository path for worktree/claim operations")
    ho.add_argument("--envelope", help="reuse an existing envelope instead of capturing")
    ho.add_argument("--candidate", help="T3 candidate checkout to export onto --branch")
    ho.add_argument("--child-cancelled", action="store_true", help="confirm task_cancel before export")
    ho.add_argument("--t3-thread")
    ho.add_argument("--t3-child")
    ho.add_argument("--transport", default="auto", choices=(*coordinator.TRANSPORTS, "auto"))
    ho.add_argument("--to-harness", help="incoming harness override")
    ho.add_argument("--to-session", help="incoming session override")
    ho.add_argument("--handover-count", type=int, help="override the label-based handover count")
    ho.add_argument("--failed-repairs", type=int, default=0)
    ho.add_argument("--completed", action="append", default=[])
    ho.add_argument("--remaining", action="append", default=[])
    ho.add_argument("--decisions", action="append", default=[])
    ho.add_argument("--key-pointers", action="append", default=[])
    ho.add_argument("--verify-command")
    ho.add_argument("--verify-status", choices=("passed", "failed", "unverified"))
    ho.add_argument("--verify-summary")
    ho.add_argument("--base")
    ho.add_argument("--no-push", action="store_true", help="keep the WIP commit local")
    ho.add_argument("--no-transfer", action="store_true", help="skip issue_claim transfer (planning only)")
    ho.add_argument("--offline", action="store_true", help="do not read GitHub labels")
    ho.add_argument("--dry-run", action="store_true", help="plan only; write nothing and spawn nothing")
    ho.add_argument("--registry", default=str(coordinator.t3.DEFAULT_REGISTRY))
    ho.add_argument("--launchers", default=str(coordinator.DEFAULT_LAUNCHERS))
    ho.add_argument("--t3-catalog", help="live orchestrator_capabilities JSON")
    ho.add_argument("--health-file", help="provider_health JSON (default: token ledger)")
    ho.add_argument("--ledger")
    ho.add_argument("--spawn-timeout", type=int, default=1800)
    ho.set_defaults(func=handover)

    tp = sub.add_parser("t3-pending", help="list queued t3 payloads waiting for an orchestrator")
    common(tp, defaults=False)
    tp.set_defaults(func=cmd_t3_pending)

    ta = sub.add_parser("t3-ack", help="acknowledge a t3 payload after delegate_task (moves the claim)")
    common(ta, defaults=False)
    ta.add_argument("dispatch_id")
    ta.add_argument("--thread", required=True, help="child thread id returned by delegate_task")
    ta.add_argument("--repo", default=".")
    ta.set_defaults(func=cmd_t3_ack)

    rc = sub.add_parser("recover", help="watchdog: snapshot expired workers, never delete work")
    common(rc)
    rc.add_argument("--dry-run", action="store_true")
    rc.add_argument("--stale-factor", type=int, default=leases.STALE_FACTOR)
    rc.add_argument("--t3-db")
    rc.set_defaults(func=cmd_recover)

    pf = sub.add_parser("provider-failed", help="mark a provider THROTTLED/EXHAUSTED after a hard 429")
    common(pf, defaults=False)
    pf.add_argument("--provider", required=True)
    pf.add_argument("--model-family", default="all")
    pf.add_argument("--status", default="EXHAUSTED", choices=("THROTTLED", "EXHAUSTED"))
    pf.add_argument("--reset-at")
    pf.add_argument("--utilization-pct")
    pf.add_argument("--ledger")
    pf.set_defaults(func=cmd_provider_failed)

    sim = sub.add_parser("simulate", help="evaluate synthetic 429/context/thrash scenarios")
    common(sim, defaults=False)
    sim.add_argument("--cases", default=str(REPO_ROOT / "config" / "engineering-harness"
                                             / "coordinator-scenarios.json"))
    sim.add_argument("--registry", default=str(coordinator.t3.DEFAULT_REGISTRY))
    sim.set_defaults(func=cmd_simulate)

    ra = sub.add_parser("review-activate", help="activate/resume event-driven review & token expiration detection")
    common(ra, defaults=False)
    ra.add_argument("--reason", default="manual_activate")
    ra.set_defaults(func=cmd_review_activate)

    rdx = sub.add_parser("review-deactivate", help="stop/pause token expiration detection until reactivated")
    common(rdx, defaults=False)
    rdx.add_argument("--reason", default="manual_deactivate")
    rdx.set_defaults(func=cmd_review_deactivate)

    rm = sub.add_parser("review-emit", help="emit a local review-ready event and activate detection")
    common(rm, defaults=False)
    rm.add_argument("--pr", type=int)
    rm.add_argument("--reason", default="ready_for_review")
    rm.set_defaults(func=cmd_review_emit)

    re_p = sub.add_parser("review-event", help="handle one review-ready event immediately with live quota probe")
    common(re_p, defaults=False)
    re_p.add_argument("--repo")
    re_p.add_argument("--pr", type=int)
    re_p.add_argument("--transport", default="auto", choices=("auto", "cli", "t3"))
    re_p.add_argument("--registry", default=str(coordinator.t3.DEFAULT_REGISTRY))
    re_p.add_argument("--launchers", default=str(coordinator.DEFAULT_LAUNCHERS))
    re_p.add_argument("--t3-catalog")
    re_p.add_argument("--health-file")
    re_p.add_argument("--ledger")
    re_p.add_argument("--idle-timeout", type=int, default=0)
    re_p.add_argument("--no-live-probe", action="store_true")
    re_p.add_argument("--force-probe", action="store_true")
    re_p.add_argument("--dry-run", action="store_true")
    re_p.add_argument("--allow-failed-ci", action="store_true")
    re_p.set_defaults(func=cmd_review_event)

    rs = sub.add_parser("review-serve", help="event-driven 0-token review dispatcher with inactivity auto-stop")
    common(rs, defaults=False)
    rs.add_argument("--repo")
    rs.add_argument("--source", choices=("auto", "webhook", "local"), default="webhook")
    rs.add_argument("--port", type=int, default=0)
    rs.add_argument("--recheck", type=float, default=60.0)
    rs.add_argument("--debounce", type=float, default=3.0)
    rs.add_argument("--idle-timeout", type=int, default=0, help="auto-stop after N idle seconds (default 0 = never)")
    rs.add_argument("--service-state", help=argparse.SUPPRESS)
    rs.add_argument("--service-lock", help=argparse.SUPPRESS)
    rs.add_argument("--activate", action="store_true", help="activate detection immediately on start")
    rs.add_argument("--passes", type=int)
    rs.add_argument("--once", action="store_true")
    rs.add_argument("--transport", default="auto", choices=("auto", "cli", "t3"))
    rs.add_argument("--registry", default=str(coordinator.t3.DEFAULT_REGISTRY))
    rs.add_argument("--launchers", default=str(coordinator.DEFAULT_LAUNCHERS))
    rs.add_argument("--t3-catalog")
    rs.add_argument("--health-file")
    rs.add_argument("--ledger")
    rs.add_argument("--no-live-probe", action="store_true")
    rs.add_argument("--dry-run", action="store_true")
    rs.add_argument("--allow-failed-ci", action="store_true")
    rs.set_defaults(func=cmd_review_serve)
    return parser


def main(argv: list[str] | None = None) -> int:
    from scripts.engineering_harness.toolpath import ensure_user_tool_path
    from scripts.pr_review_queue import GhError

    ensure_user_tool_path()
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return int(args.func(args))
    except (coordinator.CoordinatorError, leases.LeaseError, HarnessError, GhError, RuntimeError) as exc:
        print(json.dumps({"ok": False, "error": str(exc)}) if getattr(args, "json", False)
              else f"error: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
