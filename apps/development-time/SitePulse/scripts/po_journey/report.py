"""Deterministic checks, evidence-backed scoring, and local artifact rendering."""

from __future__ import annotations

import html
import json
import re
from decimal import Decimal
from pathlib import Path

from .charter import Charter


WHOLE_CURRENCY = re.compile(r"₺\s*(-?\d+)(?![\d.,])")
AMOUNT = re.compile(r"(?<![\d.,])-?(?:\d{1,3}(?:[.,\s]\d{3})+|\d+)[.,]\d{2}(?!\d)")


def amounts(text: str) -> set[Decimal]:
    text = re.sub(r"-₺\s*", "₺-", text)
    result = {Decimal(value) for value in WHOLE_CURRENCY.findall(text)}
    for value in AMOUNT.findall(text):
        whole, fraction = value[:-3], value[-2:]
        digits = re.sub(r"[^0-9-]", "", whole)
        result.add(Decimal(f"{digits}.{fraction}"))
    return result


def execution(charter: Charter, steps: list[dict], manifest: dict, ledger: dict) -> dict:
    facts = []
    for check in charter.success:
        candidate_steps = [
            step for step in steps
            if check.screen.casefold() in step["tree"].casefold()
            and check.text.casefold() in step["tree"].casefold()
        ]
        expected = Decimal(str(manifest["expected_site_totals"][check.total])) if check.total else check.amount
        lines = [
            line for line in candidate_steps[-1]["tree"].splitlines()
            if check.text.casefold() in line.casefold()
        ] if candidate_steps else []
        facts.append({
            "screen": check.screen,
            "text": check.text,
            "reached": bool(candidate_steps),
            "expected": str(expected) if expected is not None else None,
            "matched": expected is None or bool(lines) and all(expected in amounts(line) for line in lines),
        })
    completion = all(fact["reached"] for fact in facts)
    totals_match = all(fact["matched"] for fact in facts)
    ledger_ok = ledger.get("status") == "GREEN"
    clean = all(not step["console"] and not step["network"] for step in steps)
    score = 40 * completion + 30 * totals_match + 15 * ledger_ok + 15 * clean
    return {"score": score, "checks": facts, "ledger_ok": ledger_ok, "clean": clean}


def judgments(passes: list[dict], dimensions: set[str], captured_steps: set[int]) -> dict:
    accepted = []
    for review in passes:
        by_dimension = {}
        for dimension in sorted(dimensions):
            rating = review.get(dimension)
            if not isinstance(rating, dict):
                continue
            score = rating.get("score")
            step = rating.get("step")
            reason = rating.get("reason")
            if type(score) is not int or not 1 <= score <= 5:
                continue
            if type(step) is not int or step not in captured_steps or not isinstance(reason, str) or not reason.strip():
                continue
            by_dimension[dimension] = {"score": score, "step": step, "reason": reason.strip()}
        accepted.append(by_dimension)
    shared = set.intersection(*(set(review) for review in accepted)) if accepted else set()
    unstable = sorted(
        dimension for dimension in shared
        if max(review[dimension]["score"] for review in accepted)
        - min(review[dimension]["score"] for review in accepted) > 1
    )
    means = [sum(rating["score"] for rating in review.values()) / len(review) for review in accepted if review]
    score = round(25 * (sum(means) / len(means) - 1)) if means else None
    return {"score": score, "passes": accepted, "unstable": unstable, "unscored": sorted(dimensions - shared)}


def write_json(path: Path, data: object) -> None:
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def render_report(run: dict) -> str:
    def escape(value: object) -> str:
        return html.escape(str(value))

    sections = []
    for result in run["journeys"]:
        execution_result = result.get("execution", {})
        experience = result.get("experience", {})
        findings = "".join(
            f'<li><strong>{escape(finding["severity"])}</strong> {escape(finding["summary"])} '
            f'· <a href="{escape(finding["draft"])}">Issue draft</a></li>'
            for finding in result.get("findings", [])
        )
        steps = "".join(
            f'<figure><a href="{escape(step["screenshot"])}"><img src="{escape(step["screenshot"])}" '
            f'alt="Step {step["number"]} screenshot" loading="lazy"></a>'
            f'<figcaption>Step {step["number"]} · {escape(step["narration"])} '
            f'· {step["elapsed"]} s · {step["clicks"]} clicks</figcaption></figure>'
            for step in result["steps"]
        )
        score = experience.get("score")
        sections.append(
            f'<section><h2>{escape(result["id"])} · {escape(result["viewport"])}</h2>'
            f'<p>{escape(result["verdict"])} · Execution {escape(execution_result.get("score", "—"))} '
            f'· Experience {escape(score if score is not None else "—")}</p>'
            f'<p>{escape(result.get("detail", ""))}</p>'
            f'<p>{escape(", ".join(experience.get("unstable", [])))}'
            f'{" · unstable across scoring passes" if experience.get("unstable") else ""}</p>'
            f'<ul>{findings}</ul>{steps}</section>'
        )
    budget = (
        f'<p>Model tokens {escape(run["tokens_used"])} / {escape(run["token_budget"])}</p>'
        if "tokens_used" in run and "token_budget" in run else ""
    )
    return (
        '<!doctype html><html lang="en"><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width, initial-scale=1">'
        '<title>SitePulse PO journey report</title>'
        '<style>body{font:1rem system-ui;margin:2rem auto;padding:0 1rem;max-width:72rem}'
        'figure{margin:1rem 0 2rem}img{max-width:100%;height:auto;border:1px solid #777}'
        'section{border-top:1px solid #777}figcaption{margin:.5rem 0}</style>'
        f'<h1>SitePulse PO journey report</h1><p>{escape(run["id"])}</p>{budget}{"".join(sections)}</html>'
    )
