#!/usr/bin/env python3
"""Full-stack Architecture Fitness Tests (static boundary & coupling guardrails).

Verifies both the SitePulse Rust backend (`backend/src`) and Flutter frontend
(`flutter/lib`) against `docs/standards/ARCHITECTURE_STANDARDS.md`.

Hard rules (any violation fails immediately):
* `be-domain-purity`        `backend/crates/sitepulse-domain/src/domain/` must not depend on `db`,
                            `handlers`, `services`, `state`, `auth`, `authorization`,
                            `app`, `scheduler`, `axum`, `tokio_postgres`,
                            `deadpool_postgres`, `reqwest`, or `std::env`.
* `be-domain-package-source` Every Rust file under the `sitepulse-domain` crate's domain module
                            tree must be mounted by its normal Rust module declarations.
* `be-service-no-transport` `backend/src/services/` must not import `crate::handlers`
                            or `axum::`.
* `fe-design-system-purity` `flutter/lib/ui/design_system/` must not import
                            `dashboard_controller`, `*_api.dart`, `api_client.dart`,
                            `sitepulse_data`, `repositories/`, or `package:http`.
* `fe-domain-purity`        sitepulse_domain must not import Flutter, HTTP, or data;
                            compatibility code under app/domain must not import Flutter or HTTP.
* `fe-domain-no-ui`         `flutter/lib/domain/` must not import `ui/` modules.
* `fe-domain-repo-purity`   `flutter/lib/domain/repositories/` must not import `services/` or `data/`.
* `fe-data-no-app`          `sitepulse_data` must not import the root application package.
* `fe-no-dart-import-cycles` `flutter/lib/` must have zero file-level import cycles.
* `fe-ui-no-raw-http`       UI files (excluding the legacy `dashboard_controller.dart`)
                            must not import `package:http/http.dart`.
* `fe-ui-direct-api-imports` Non-controller UI files must not import `*_api.dart`,
                            `api_client.dart`, or `lib/data/` directly.
* `be-cargo-workspace-boundaries` Cargo workspace crates must exist and follow the
                                  domain → application → adapter dependency direction.
* `fe-pub-workspace-boundaries` Dart workspace packages must exist and follow the
                                domain/data/design-system dependency direction.

Ratchet rules (counts may only stay equal or decrease; `--update-baseline` records
improvements after refactoring, and any missing key in an existing baseline file
fails the check):
* `be-handler-db-import`              Handler files referencing `crate::db`.
* `be-service-raw-sql`                Raw SQL statements embedded in string literals in `src/services/`.
* `be-handler-raw-sql`                Raw SQL statements embedded in string literals in `src/handlers/`.
* `be-reverse-layer-import`           `src/db/` -> `crate::{services,state}` or
                                      `src/models/` -> `crate::{services,auth}` edges.
* `be-module-cycles`                  Bidirectional top-level Rust module pairs.
* `be-oversized-files`                Rust production files exceeding 800 LOC.
* `fe-dashboard-controller-loc`       Total LOC across `dashboard_controller*.dart`.
* `fe-dashboard-controller-dependents` Non-controller UI files referencing `DashboardController`.
* `fe-ui-direct-api-imports`          Baseline lock (`0`) for non-controller UI direct API/data imports.
* `fe-oversized-files`                Dart production files exceeding 800 LOC.

Usage:
    python3 scripts/architecture_fitness_lint.py
    python3 scripts/architecture_fitness_lint.py --json
    python3 scripts/architecture_fitness_lint.py --update-baseline
    python3 scripts/architecture_fitness_lint.py --root apps/development-time/SitePulse
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import tomllib
from collections import defaultdict
from dataclasses import asdict, dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_BASELINE = ROOT / "scripts" / "architecture_fitness_baseline.json"
MAX_FILE_LOC = 800

BE_DOMAIN_FORBIDDEN_CRATE_MODS = frozenset(
    {"db", "handlers", "services", "state", "auth", "authorization", "app", "scheduler"}
)
BE_DOMAIN_FORBIDDEN_EXT_RE = re.compile(
    r"\b(?:axum|tokio_postgres|deadpool_postgres|reqwest)(?:::|\s+as\b|\s*;)"
    r"|\bstd::env\b|\benv::var\("
)
BE_SERVICE_AXUM_RE = re.compile(r"\baxum(?:::|\s+as\b|\s*;)|\buse\s+axum\b")
BE_CRATE_GROUP_RE = re.compile(r"\buse\s+crate::\{")
BE_CRATE_FLAT_RE = re.compile(r"\bcrate::([a-zA-Z_][a-zA-Z0-9_]*)")
RUST_CFG_TEST_MOD_RE = re.compile(
    r"#\[cfg\(test\)\](?:\s*#\[[^\]]*\])*\s*(?:pub(?:\([^)]*\))?\s+)?mod\b"
)
SQL_STMT_RE = re.compile(
    r"\b(?:SELECT\s+.+?\s+FROM|INSERT\s+INTO|UPDATE\s+\w+\s+SET|DELETE\s+FROM)\b",
    re.IGNORECASE | re.DOTALL,
)
DART_IMPORT_RE = re.compile(r"^\s*(?:import|export)\s+['\"]([^'\"]+)['\"]", re.MULTILINE)
FE_DS_FORBIDDEN_RE = re.compile(
    r"(?:dashboard_controller|api_client\.dart|_api\.dart|(?:^|/|\.\./)data/|sitepulse_data|repositories/|package:http/)"
)
FE_UI_API_IMPORT_RE = re.compile(r"(?:api_client\.dart|_api\.dart|(?:^|/|\.\./)data/)")
FE_DOMAIN_REPO_FORBIDDEN_RE = re.compile(r"(?:^|/|\.\./)(?:services|data)/")
FE_RAW_HTTP_RE = re.compile(r"package:http/http\.dart")


@dataclass
class Finding:
    rule: str
    file: str
    line: int
    message: str


def _strip_rust_test_mod(source: str) -> str:
    """Drop trailing `#[cfg(test)] mod ...` block without hiding code after mid-file test helpers."""
    m = RUST_CFG_TEST_MOD_RE.search(source)
    return source[: m.start()] if m else source


def _scan_rust_code_and_strings(source: str) -> tuple[str, list[str]]:
    """Strip Rust comments & string/char contents while preserving line numbers, and collect string literals.

    Handles `//` line comments, nested `/* ... */` block comments, char/byte-char literals
    (`'"'`, `b'"'`, `'\\''`, `'\\\\'`, `'\\u{..}'`, `'x'`) without confusing lifetimes (`'a`),
    standard `"..."` / `b"..."` strings with escapes, and raw strings `r"..."`, `r#"..."#`,
    `br#"..."#`. Paths inside `macro_rules!` bodies remain code and are scanned normally.
    """
    code_chars: list[str] = []
    strings: list[str] = []
    n = len(source)
    i = 0

    while i < n:
        ch = source[i]

        # Line comment //
        if ch == "/" and i + 1 < n and source[i + 1] == "/":
            while i < n and source[i] != "\n":
                code_chars.append(" ")
                i += 1
            continue

        # Nested block comment /* ... */
        if ch == "/" and i + 1 < n and source[i + 1] == "*":
            depth = 1
            code_chars.extend((" ", " "))
            i += 2
            while i < n and depth > 0:
                if source[i] == "/" and i + 1 < n and source[i + 1] == "*":
                    depth += 1
                    code_chars.extend((" ", " "))
                    i += 2
                elif source[i] == "*" and i + 1 < n and source[i + 1] == "/":
                    depth -= 1
                    code_chars.extend((" ", " "))
                    i += 2
                else:
                    code_chars.append("\n" if source[i] == "\n" else " ")
                    i += 1
            continue

        # Char or byte-char literal: 'x', '"', '\'', '\\', '\x22', '\u{0022}', b'"'
        # Must precede '"' handling so `'"'` does not open a string literal; lifetimes like `'a`
        # fall through untouched.
        char_quote = -1
        if ch == "'":
            char_quote = i
        elif (
            ch == "b"
            and i + 1 < n
            and source[i + 1] == "'"
            and (i == 0 or not (source[i - 1].isalnum() or source[i - 1] == "_"))
        ):
            char_quote = i + 1

        if char_quote != -1 and char_quote + 2 < n:
            nxt = source[char_quote + 1]
            if nxt == "\\":
                # Escaped char literal: scan to closing '\'' on the same line.
                j = char_quote + 2
                if j < n and source[j] != "\n":
                    j += 1  # consume escaped char (e.g. '\'' or '\\' or 'u')
                while j < n and source[j] not in ("'", "\n"):
                    j += 1
                if j < n and source[j] == "'":
                    code_chars.extend(" " * (j + 1 - i))
                    i = j + 1
                    continue
            elif nxt not in ("'", "\n") and source[char_quote + 2] == "'":
                code_chars.extend(" " * (char_quote + 3 - i))
                i = char_quote + 3
                continue

        # Raw string literal: r"...", r#"..."#, br"...", br#"..."#
        raw_start = -1
        if ch == "r" and (i == 0 or not (source[i - 1].isalnum() or source[i - 1] == "_")):
            raw_start = i + 1
        elif (
            ch == "b"
            and i + 1 < n
            and source[i + 1] == "r"
            and (i == 0 or not (source[i - 1].isalnum() or source[i - 1] == "_"))
        ):
            raw_start = i + 2

        if raw_start != -1:
            j = raw_start
            while j < n and source[j] == "#":
                j += 1
            if j < n and source[j] == '"':
                hashes = j - raw_start
                # Emit prefix + opening quote into code_chars
                for k in range(i, j + 1):
                    code_chars.append(source[k])
                content_start = j + 1
                i = content_start
                closing = '"' + ("#" * hashes)
                end_idx = source.find(closing, i)
                if end_idx == -1:
                    end_idx = n
                strings.append(source[content_start:end_idx])
                for k in range(content_start, end_idx):
                    code_chars.append("\n" if source[k] == "\n" else " ")
                if end_idx < n:
                    for k in range(end_idx, end_idx + len(closing)):
                        code_chars.append(source[k])
                    i = end_idx + len(closing)
                else:
                    i = n
                continue

        # Normal string literal "..." (including b"...")
        if ch == '"':
            code_chars.append('"')
            i += 1
            buf: list[str] = []
            while i < n:
                c = source[i]
                if c == "\\" and i + 1 < n:
                    buf.append(c)
                    buf.append(source[i + 1])
                    code_chars.append(" ")
                    code_chars.append("\n" if source[i + 1] == "\n" else " ")
                    i += 2
                    continue
                if c == '"':
                    code_chars.append('"')
                    i += 1
                    break
                buf.append(c)
                code_chars.append("\n" if c == "\n" else " ")
                i += 1
            strings.append("".join(buf))
            continue

        code_chars.append(ch)
        i += 1

    return "".join(code_chars), strings


def _extract_rust_crate_imports(code: str) -> list[tuple[int, str]]:
    """Return `(lineno, top_level_module)` for both flat `crate::x` and grouped `use crate::{...}`."""
    results: list[tuple[int, str]] = []

    # 1. Flat `crate::mod_name` references
    for m in BE_CRATE_FLAT_RE.finditer(code):
        lineno = code.count("\n", 0, m.start()) + 1
        results.append((lineno, m.group(1)))

    # 2. Grouped `use crate::{ ... };` (including multi-line and nested braces)
    n = len(code)
    for m in BE_CRATE_GROUP_RE.finditer(code):
        pos = m.end()  # index right after '{'
        depth = 1
        item_start = pos
        i = pos
        while i < n and depth > 0:
            c = code[i]
            if c == "{":
                depth += 1
            elif c == "}":
                depth -= 1
                if depth == 0:
                    segment = code[item_start:i]
                    ident_m = re.match(r"\s*([a-zA-Z_][a-zA-Z0-9_]*)", segment)
                    if ident_m and ident_m.group(1) != "self":
                        lineno = code.count("\n", 0, item_start + ident_m.start(1)) + 1
                        results.append((lineno, ident_m.group(1)))
                    break
            elif c == "," and depth == 1:
                segment = code[item_start:i]
                ident_m = re.match(r"\s*([a-zA-Z_][a-zA-Z0-9_]*)", segment)
                if ident_m and ident_m.group(1) != "self":
                    lineno = code.count("\n", 0, item_start + ident_m.start(1)) + 1
                    results.append((lineno, ident_m.group(1)))
                item_start = i + 1
            i += 1

    # Keep deterministic ordering across runs (line number, then module name).
    results.sort(key=lambda item: (item[0], item[1]))
    return results


def _strip_dart_line_comments(source: str) -> str:
    lines = []
    for line in source.splitlines():
        m = re.search(r"(?<!:)//", line)
        lines.append(line[: m.start()] if m else line)
    return "\n".join(lines)


def _find_sccs(graph: dict[str, set[str]], nodes: list[str]) -> list[list[str]]:
    """Tarjan's algorithm returning strongly connected components of size > 1."""
    index_counter = [0]
    stack: list[str] = []
    lowlink: dict[str, int] = {}
    index: dict[str, int] = {}
    on_stack: set[str] = set()
    cycles: list[list[str]] = []

    def strongconnect(v: str) -> None:
        index[v] = lowlink[v] = index_counter[0]
        index_counter[0] += 1
        stack.append(v)
        on_stack.add(v)
        for w in sorted(graph.get(v, ())):
            if w not in index:
                strongconnect(w)
                lowlink[v] = min(lowlink[v], lowlink[w])
            elif w in on_stack:
                lowlink[v] = min(lowlink[v], index[w])
        if lowlink[v] == index[v]:
            scc: list[str] = []
            while True:
                w = stack.pop()
                on_stack.remove(w)
                scc.append(w)
                if w == v:
                    break
            if len(scc) > 1:
                cycles.append(sorted(scc))

    for n in sorted(nodes):
        if n not in index:
            strongconnect(n)
    return sorted(cycles)


def analyze_backend(backend_src: Path) -> tuple[list[Finding], dict[str, int], dict[str, list[str]]]:
    findings: list[Finding] = []
    details: dict[str, list[str]] = defaultdict(list)

    handler_db_files: set[str] = set()
    service_raw_sql = 0
    handler_raw_sql = 0
    reverse_layer_imports = 0
    oversized_files = 0
    module_edges: dict[str, set[str]] = defaultdict(set)

    if not backend_src.exists():
        return findings, {
            "be-handler-db-import": 0,
            "be-service-raw-sql": 0,
            "be-handler-raw-sql": 0,
            "be-reverse-layer-import": 0,
            "be-module-cycles": 0,
            "be-oversized-files": 0,
        }, {}

    for path in sorted(backend_src.rglob("*.rs")):
        rel = path.relative_to(backend_src).as_posix()
        rel_full = f"backend/src/{rel}"
        raw = path.read_text(encoding="utf-8", errors="ignore")
        prod_raw = _strip_rust_test_mod(raw)
        prod_code, prod_strings = _scan_rust_code_and_strings(prod_raw)
        prod_lines = prod_code.splitlines()
        parts = path.relative_to(backend_src).parts
        top_mod = parts[0] if len(parts) > 1 else path.stem

        loc = len(raw.splitlines())
        if loc > MAX_FILE_LOC:
            oversized_files += 1
            details["be-oversized-files"].append(f"{rel_full} ({loc} LOC)")

        crate_imports = _extract_rust_crate_imports(prod_code)

        # Hard rule: be-domain-purity (both external crates/env and flat/grouped crate:: imports)
        if top_mod == "domain":
            for lineno, line in enumerate(prod_lines, 1):
                if BE_DOMAIN_FORBIDDEN_EXT_RE.search(line):
                    findings.append(
                        Finding(
                            "be-domain-purity",
                            rel_full,
                            lineno,
                            f"Forbidden infrastructure/env dependency in domain: {line.strip()[:100]}",
                        )
                    )
            for lineno, target in crate_imports:
                if target in BE_DOMAIN_FORBIDDEN_CRATE_MODS:
                    findings.append(
                        Finding(
                            "be-domain-purity",
                            rel_full,
                            lineno,
                            f"Forbidden outer-layer crate import in domain: crate::{target}",
                        )
                    )

        # Hard rule: be-service-no-transport (axum and flat/grouped crate::handlers)
        if top_mod == "services":
            for lineno, line in enumerate(prod_lines, 1):
                if BE_SERVICE_AXUM_RE.search(line):
                    findings.append(
                        Finding(
                            "be-service-no-transport",
                            rel_full,
                            lineno,
                            f"Service layer must not depend on HTTP transport: {line.strip()[:100]}",
                        )
                    )
            for lineno, target in crate_imports:
                if target == "handlers":
                    findings.append(
                        Finding(
                            "be-service-no-transport",
                            rel_full,
                            lineno,
                            "Service layer must not depend on crate::handlers",
                        )
                    )

        # Cross-module graph & ratchet metrics (flat + grouped crate:: imports)
        for lineno, target in crate_imports:
            if target != top_mod:
                module_edges[top_mod].add(target)
            if top_mod == "handlers" and target == "db":
                handler_db_files.add(rel_full)
            if top_mod == "db" and target in ("services", "state"):
                reverse_layer_imports += 1
                details["be-reverse-layer-import"].append(f"{rel_full}:{lineno} -> crate::{target}")
            if top_mod == "models" and target in ("services", "auth"):
                reverse_layer_imports += 1
                details["be-reverse-layer-import"].append(f"{rel_full}:{lineno} -> crate::{target}")

        # Raw SQL embedded inside production string literals (multi-line safe, ignores comments)
        if top_mod in ("services", "handlers"):
            sql_hits = sum(len(SQL_STMT_RE.findall(s)) for s in prod_strings)
            if sql_hits:
                if top_mod == "services":
                    service_raw_sql += sql_hits
                    details["be-service-raw-sql"].append(f"{rel_full} ({sql_hits})")
                else:
                    handler_raw_sql += sql_hits
                    details["be-handler-raw-sql"].append(f"{rel_full} ({sql_hits})")

    package_lib = backend_src.parent / "crates" / "sitepulse-domain" / "src" / "lib.rs"
    package_domain_root = package_lib.parent / "domain"
    if package_domain_root.exists():
        for source in sorted(package_domain_root.rglob("*.rs")):
            raw = source.read_text(encoding="utf-8", errors="ignore")
            prod_raw = _strip_rust_test_mod(raw)
            prod_code, _ = _scan_rust_code_and_strings(prod_raw)
            rel_full = f"backend/crates/sitepulse-domain/src/{source.relative_to(package_lib.parent).as_posix()}"
            for lineno, line in enumerate(prod_code.splitlines(), 1):
                if BE_DOMAIN_FORBIDDEN_EXT_RE.search(line):
                    findings.append(
                        Finding(
                            "be-domain-purity",
                            rel_full,
                            lineno,
                            f"Forbidden infrastructure/env dependency in domain: {line.strip()[:100]}",
                        )
                    )
            for lineno, target in _extract_rust_crate_imports(prod_code):
                if target in BE_DOMAIN_FORBIDDEN_CRATE_MODS:
                    findings.append(
                        Finding(
                            "be-domain-purity",
                            rel_full,
                            lineno,
                            f"Forbidden outer-layer crate import in domain: crate::{target}",
                        )
                    )

    legacy_domain_root = backend_src / "domain"
    domain_source_roots = [root for root in (legacy_domain_root, package_domain_root) if root.exists()]
    if domain_source_roots:
        package_source = package_lib.read_text(encoding="utf-8", errors="ignore") if package_lib.exists() else ""
        domain_module = re.search(
            r"^\s*(?:pub(?:\([^)]*\))?\s+)?mod\s+domain\s*;",
            package_source,
            re.MULTILINE,
        )
        mounted: set[Path] = set()
        pending: list[Path] = []
        if domain_module:
            candidates = (
                package_lib.parent / "domain.rs",
                package_lib.parent / "domain" / "mod.rs",
            )
            module_root = next((candidate for candidate in candidates if candidate.is_file()), None)
            if module_root:
                pending.append(module_root.resolve())
        module_declaration = re.compile(
            r"^\s*(?:pub(?:\([^)]*\))?\s+)?mod\s+([A-Za-z_][A-Za-z0-9_]*)\s*;",
            re.MULTILINE,
        )
        while pending:
            module_file = pending.pop()
            if module_file in mounted or not module_file.is_file():
                continue
            mounted.add(module_file)
            child_root = (
                module_file.parent
                if module_file.name == "mod.rs"
                else module_file.parent / module_file.stem
            )
            module_text = module_file.read_text(encoding="utf-8", errors="ignore")
            for declaration in module_declaration.finditer(module_text):
                name = declaration.group(1)
                candidates = (child_root / f"{name}.rs", child_root / name / "mod.rs")
                child = next((candidate for candidate in candidates if candidate.is_file()), None)
                if child is not None:
                    pending.append(child.resolve())

        for domain_root in domain_source_roots:
            for source in sorted(domain_root.rglob("*.rs")):
                if source.resolve() in mounted:
                    continue
                if source.is_relative_to(backend_src.parent.parent):
                    rel_file = source.relative_to(backend_src.parent.parent).as_posix()
                else:
                    rel_file = f"backend/src/{source.relative_to(backend_src).as_posix()}"
                findings.append(
                    Finding(
                        "be-domain-package-source",
                        rel_file,
                        1,
                        "Rust domain source must be mounted by sitepulse-domain's normal module declarations",
                    )
                )

    # Bidirectional top-level module pairs
    module_cycles: list[str] = []
    seen_pairs: set[tuple[str, str]] = set()
    for a, targets in sorted(module_edges.items()):
        for b in sorted(targets):
            if a in module_edges.get(b, set()):
                pair = (min(a, b), max(a, b))
                if pair not in seen_pairs:
                    seen_pairs.add(pair)
                    module_cycles.append(f"{pair[0]} <-> {pair[1]}")

    details["be-handler-db-import"] = sorted(handler_db_files)
    details["be-module-cycles"] = module_cycles

    counts = {
        "be-handler-db-import": len(handler_db_files),
        "be-service-raw-sql": service_raw_sql,
        "be-handler-raw-sql": handler_raw_sql,
        "be-reverse-layer-import": reverse_layer_imports,
        "be-module-cycles": len(module_cycles),
        "be-oversized-files": oversized_files,
    }
    return findings, counts, dict(details)


def analyze_frontend(flutter_lib: Path) -> tuple[list[Finding], dict[str, int], dict[str, list[str]]]:
    findings: list[Finding] = []
    details: dict[str, list[str]] = defaultdict(list)

    if not flutter_lib.exists():
        return findings, {
            "fe-dashboard-controller-loc": 0,
            "fe-dashboard-controller-dependents": 0,
            "fe-ui-direct-api-imports": 0,
            "fe-oversized-files": 0,
        }, {}

    flutter_root = flutter_lib.parent
    package_sources = [
        flutter_lib,
        flutter_root / "packages/sitepulse_domain/lib",
        flutter_root / "packages/sitepulse_data/lib",
        flutter_root / "packages/sitepulse_design_system/lib",
    ]
    dart_files: dict[Path, str] = {}
    for source_root in package_sources:
        if source_root.exists():
            for source in sorted(source_root.rglob("*.dart")):
                rel = source.relative_to(source_root).as_posix()
                if source_root == flutter_lib and rel.startswith("domain/"):
                    rel = f"app/{rel}"
                dart_files[source.resolve()] = rel
    dart_graph: dict[str, set[str]] = defaultdict(set)

    dc_loc = 0
    dc_dependents: list[str] = []
    dc_dependent_libraries: set[Path] = set()
    ui_direct_api: list[str] = []
    oversized_files = 0

    for abs_path, rel in sorted(dart_files.items(), key=lambda item: item[1]):
        rel_full = f"flutter/{rel}"
        raw = abs_path.read_text(encoding="utf-8", errors="ignore")
        code = _strip_dart_line_comments(raw)
        loc = len(raw.splitlines())

        if loc > MAX_FILE_LOC:
            oversized_files += 1
            details["fe-oversized-files"].append(f"{rel_full} ({loc} LOC)")

        is_dc = rel.startswith("ui/dashboard/dashboard_controller")
        is_controller = is_dc
        if is_dc:
            dc_loc += loc
        elif rel.startswith("ui/") and re.search(r"\bDashboardController\b", code):
            part_of = re.search(
                r"^\s*part\s+of\s+['\"]([^'\"]+)['\"]\s*;",
                raw,
                re.MULTILINE,
            )
            library_path = (
                (abs_path.parent / part_of.group(1)).resolve()
                if part_of
                else abs_path
            )
            if library_path not in dc_dependent_libraries:
                dc_dependent_libraries.add(library_path)
                library_rel = dart_files.get(library_path, rel)
                dc_dependents.append(f"flutter/{library_rel}")

        # Build import graph and inspect import rules
        has_direct_api_import = False
        for lineno, line in enumerate(code.splitlines(), 1):
            m = DART_IMPORT_RE.match(line)
            if not m:
                continue
            imp = m.group(1)

            # Hard rule: fe-design-system-purity
            if rel.startswith("ui/design_system/") and FE_DS_FORBIDDEN_RE.search(imp):
                findings.append(
                    Finding(
                        "fe-design-system-purity",
                        rel_full,
                        lineno,
                        f"Design system widget must remain controller/API-free: {imp}",
                    )
                )

            # Hard rule: fe-domain-no-ui
            if (rel.startswith("domain/") or rel.startswith("app/domain/")) and (
                "/ui/" in imp or imp.startswith("../ui/") or imp.startswith("package:sitepulse/ui/")
            ):
                findings.append(
                    Finding(
                        "fe-domain-no-ui",
                        rel_full,
                        lineno,
                        f"Domain layer must not depend on UI layer: {imp}",
                    )
                )

            # Hard rule: fe-domain-purity
            workspace_domain_import = rel.startswith("domain/") and re.search(
                r"(?:package:flutter/|package:http/|package:sitepulse_data/)", imp
            )
            legacy_domain_import = rel.startswith("app/domain/") and re.search(
                r"(?:package:flutter/|package:http/)", imp
            )
            if workspace_domain_import or legacy_domain_import:
                findings.append(
                    Finding(
                        "fe-domain-purity",
                        rel_full,
                        lineno,
                        f"Domain package must not depend on Flutter, HTTP, or data: {imp}",
                    )
                )

            # Hard rule: fe-domain-repo-purity
            if (rel.startswith("domain/repositories/") or rel.startswith("app/domain/repositories/")) and FE_DOMAIN_REPO_FORBIDDEN_RE.search(imp):
                findings.append(
                    Finding(
                        "fe-domain-repo-purity",
                        rel_full,
                        lineno,
                        f"Domain repository must not depend on services or data layer: {imp}",
                    )
                )

            # Hard rule: fe-ui-no-raw-http (allow legacy dashboard_controller.dart only)
            if rel.startswith("ui/") and not is_dc and FE_RAW_HTTP_RE.search(imp):
                findings.append(
                    Finding(
                        "fe-ui-no-raw-http",
                        rel_full,
                        lineno,
                        f"UI file must not import package:http directly: {imp}",
                    )
                )

            # Hard rule + 0 baseline: non-controller UI files importing API clients or data layer directly
            if rel.startswith("ui/") and not is_controller and FE_UI_API_IMPORT_RE.search(imp):
                has_direct_api_import = True
                findings.append(
                    Finding(
                        "fe-ui-direct-api-imports",
                        rel_full,
                        lineno,
                        f"UI file must use repository interfaces instead of direct API/data imports: {imp}",
                    )
                )
            if rel.startswith("data/") and imp.startswith("package:sitepulse/"):
                findings.append(
                    Finding(
                        "fe-data-no-app",
                        rel_full,
                        lineno,
                        f"Data package must not depend on the application package: {imp}",
                    )
                )

            # Resolve internal graph edge for cycle detection
            package_roots = {
                "package:sitepulse/": flutter_lib,
                "package:sitepulse_domain/": flutter_root / "packages/sitepulse_domain/lib",
                "package:sitepulse_data/": flutter_root / "packages/sitepulse_data/lib",
                "package:sitepulse_design_system/": flutter_root / "packages/sitepulse_design_system/lib",
            }
            resolved_package = False
            for prefix, package_root in package_roots.items():
                if imp.startswith(prefix):
                    target = (package_root / imp.removeprefix(prefix)).resolve()
                    if target in dart_files:
                        dart_graph[rel].add(dart_files[target])
                    resolved_package = True
                    break
            if resolved_package:
                continue
            if not imp.startswith("dart:") and not imp.startswith("package:"):
                target = (abs_path.parent / imp).resolve()
                if target in dart_files:
                    dart_graph[rel].add(dart_files[target])

        if has_direct_api_import:
            ui_direct_api.append(rel_full)

    # Hard rule: fe-no-dart-import-cycles
    for cycle in _find_sccs(dart_graph, list(dart_files.values())):
        findings.append(
            Finding(
                "fe-no-dart-import-cycles",
                f"flutter/{cycle[0]}",
                1,
                f"Dart import cycle detected: {' -> '.join(cycle)}",
            )
        )

    details["fe-dashboard-controller-dependents"] = dc_dependents
    details["fe-ui-direct-api-imports"] = ui_direct_api

    counts = {
        "fe-dashboard-controller-loc": dc_loc,
        "fe-dashboard-controller-dependents": len(dc_dependents),
        "fe-ui-direct-api-imports": len(ui_direct_api),
        "fe-oversized-files": oversized_files,
    }
    return findings, counts, dict(details)


def analyze_workspace_boundaries(sitepulse_root: Path) -> list[Finding]:
    """Validate declared Rust and Dart package membership and dependency direction."""
    findings: list[Finding] = []
    backend = sitepulse_root / "backend"
    cargo = backend / "Cargo.toml"
    if cargo.exists():
        workspace_members = set(tomllib.loads(cargo.read_text(encoding="utf-8")).get("workspace", {}).get("members", []))
        for member in ("crates/sitepulse-domain", "crates/sitepulse-app", "crates/sitepulse-db", "crates/sitepulse-http"):
            if member not in workspace_members:
                findings.append(Finding("be-cargo-workspace-boundaries", "backend/Cargo.toml", 1,
                                        f"Cargo workspace is missing member {member}"))
        manifests = [cargo, *(backend / f"crates/{name}/Cargo.toml" for name in (
            "sitepulse-domain", "sitepulse-app", "sitepulse-db", "sitepulse-http"
        ))]
        packages: dict[str, tuple[Path, set[str]]] = {}
        for manifest in manifests:
            if not manifest.exists():
                findings.append(Finding("be-cargo-workspace-boundaries", str(manifest.relative_to(sitepulse_root)), 1,
                                        "Required Cargo workspace package manifest is missing"))
                continue
            data = tomllib.loads(manifest.read_text(encoding="utf-8"))
            package = data.get("package", {}).get("name")
            if not package:
                continue
            deps: set[str] = set()
            for section in ("dependencies", "dev-dependencies", "build-dependencies"):
                deps.update(data.get(section, {}).keys())
            packages[package] = (manifest, deps)
        required = {"sitepulse-backend", "sitepulse-domain", "sitepulse-app", "sitepulse-db", "sitepulse-http"}
        for missing in sorted(required - packages.keys()):
            findings.append(Finding("be-cargo-workspace-boundaries", "backend/Cargo.toml", 1,
                                    f"Required workspace package {missing} is missing"))
        allowed = {
            "sitepulse-domain": set(),
            "sitepulse-app": {"sitepulse-domain"},
            "sitepulse-db": {"sitepulse-app", "sitepulse-domain"},
            "sitepulse-http": {"sitepulse-app", "sitepulse-domain"},
        }
        for package, permitted in allowed.items():
            if package not in packages:
                continue
            manifest, deps = packages[package]
            forbidden = sorted((deps & required) - permitted)
            if forbidden:
                findings.append(Finding("be-cargo-workspace-boundaries", str(manifest.relative_to(sitepulse_root)), 1,
                                        f"{package} has forbidden dependency edges: {', '.join(forbidden)}"))

    flutter = sitepulse_root / "flutter"
    root_pubspec = flutter / "pubspec.yaml"
    if root_pubspec.exists():
        root_text = root_pubspec.read_text(encoding="utf-8")
        expected = {"packages/sitepulse_domain", "packages/sitepulse_data", "packages/sitepulse_design_system"}
        workspace_lines = _pub_workspace_members(root_text)
        for missing in sorted(expected - workspace_lines):
            findings.append(Finding("fe-pub-workspace-boundaries", "flutter/pubspec.yaml", 1,
                                    f"Pub workspace is missing {missing}"))
        for name, forbidden in {
            "sitepulse_domain": {"flutter", "http", "sitepulse_data", "sitepulse_design_system"},
            "sitepulse_design_system": {"http", "sitepulse_data"},
            "sitepulse_data": {"sitepulse_design_system"},
        }.items():
            manifest = flutter / "packages" / name / "pubspec.yaml"
            if not manifest.exists():
                findings.append(Finding("fe-pub-workspace-boundaries", str(manifest.relative_to(sitepulse_root)), 1,
                                        "Required Pub workspace package manifest is missing"))
                continue
            text = manifest.read_text(encoding="utf-8")
            if not re.search(r"^resolution:\s*workspace\s*$", text, re.M):
                findings.append(Finding("fe-pub-workspace-boundaries", str(manifest.relative_to(sitepulse_root)), 1,
                                        "Workspace package must declare resolution: workspace"))
            sections = re.findall(r"^(?:dependencies|dev_dependencies):\s*\n((?:^[ \t]+.*\n|^\n)*)", text, re.M)
            deps = {match.group(1) for section in sections for match in re.finditer(r"^  ([A-Za-z0-9_]+):", section, re.M)}
            bad = sorted(deps & forbidden)
            if bad:
                findings.append(Finding("fe-pub-workspace-boundaries", str(manifest.relative_to(sitepulse_root)), 1,
                                        f"{name} has forbidden dependencies: {', '.join(bad)}"))
    return findings


def _pub_workspace_members(pubspec: str) -> set[str]:
    """Read only list entries inside the root pubspec's top-level workspace block."""
    lines = pubspec.splitlines()
    workspace_index = next(
        (index for index, line in enumerate(lines) if re.fullmatch(r"workspace:\s*(?:#.*)?", line)),
        None,
    )
    if workspace_index is None:
        return set()

    members: set[str] = set()
    for line in lines[workspace_index + 1 :]:
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if not line[0].isspace():
            break
        match = re.match(r"^\s+-\s+(['\"]?)([^#'\"\s]+)\1\s*(?:#.*)?$", line)
        if match:
            members.add(match.group(2))
    return members


def run_fitness_check(
    sitepulse_root: Path,
    baseline_path: Path | None,
    update_baseline: bool = False,
) -> dict:
    be_findings, be_counts, be_details = analyze_backend(sitepulse_root / "backend" / "src")
    fe_findings, fe_counts, fe_details = analyze_frontend(sitepulse_root / "flutter" / "lib")

    workspace_findings = analyze_workspace_boundaries(sitepulse_root)
    findings = be_findings + fe_findings + workspace_findings
    counts = {**be_counts, **fe_counts}
    details = {**be_details, **fe_details}

    baseline: dict[str, int] = {}
    has_baseline_file = bool(baseline_path and baseline_path.exists())
    if has_baseline_file and baseline_path is not None:
        baseline = json.loads(baseline_path.read_text(encoding="utf-8"))

    ratchet_exceeded: list[dict] = []
    ratchet_improved: list[dict] = []

    if update_baseline and baseline_path:
        if has_baseline_file:
            # Only allow lowering existing keys or seeding new ones, never raising existing limits.
            new_baseline = dict(baseline)
            for k, v in counts.items():
                if k not in new_baseline or v <= new_baseline[k]:
                    new_baseline[k] = v
                else:
                    ratchet_exceeded.append({"metric": k, "current": v, "baseline": new_baseline[k]})
        else:
            new_baseline = dict(counts)
        if not ratchet_exceeded:
            baseline_path.write_text(json.dumps(new_baseline, indent=2, sort_keys=True) + "\n", encoding="utf-8")
            baseline = new_baseline
    elif has_baseline_file:
        for k, current in sorted(counts.items()):
            limit = baseline.get(k)
            if limit is None:
                ratchet_exceeded.append(
                    {"metric": k, "current": current, "baseline": None, "reason": "missing_baseline_key"}
                )
                continue
            if current > limit:
                ratchet_exceeded.append({"metric": k, "current": current, "baseline": limit})
            elif current < limit:
                ratchet_improved.append({"metric": k, "current": current, "baseline": limit})

    passed = (not findings) and (not ratchet_exceeded)
    return {
        "passed": passed,
        "hard_findings": [asdict(f) for f in findings],
        "counts": counts,
        "baseline": baseline,
        "ratchet_exceeded": ratchet_exceeded,
        "ratchet_improved": ratchet_improved,
        "details": details,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("--root", type=Path, default=ROOT, help="SitePulse directory containing backend/ and flutter/")
    parser.add_argument("--baseline", type=Path, default=DEFAULT_BASELINE, help="JSON ratchet baseline file")
    parser.add_argument("--json", action="store_true", help="Emit machine-readable JSON output")
    parser.add_argument(
        "--update-baseline",
        action="store_true",
        help="Write/lower the baseline file (refuses to raise existing limits)",
    )
    parser.add_argument("--details", action="store_true", help="Include per-metric offender lists in text output")
    args = parser.parse_args(argv)

    report = run_fitness_check(args.root, args.baseline, update_baseline=args.update_baseline)

    if args.json:
        print(json.dumps(report, indent=2))
    else:
        print("SitePulse Architecture Fitness Check")
        print("=" * 40)
        if report["hard_findings"]:
            print(f"\nHARD RULE VIOLATIONS ({len(report['hard_findings'])}):")
            for f in report["hard_findings"]:
                print(f"  [{f['rule']}] {f['file']}:{f['line']} — {f['message']}")
        else:
            print("Hard rules: 0 violations (PASS)")

        print("\nArchitecture Ratchet Metrics:")
        for metric, value in sorted(report["counts"].items()):
            base = report["baseline"].get(metric)
            if base is None:
                status = "FAIL (MISSING KEY)" if report["baseline"] else "NO BASELINE"
            elif value > base:
                status = "FAIL"
            elif value < base:
                status = "IMPROVED"
            else:
                status = "OK"
            base_str = f" / limit {base}" if base is not None else ""
            print(f"  {metric:36s}: {value:5d}{base_str:14s} [{status}]")
            if args.details and report["details"].get(metric):
                for item in report["details"][metric][:15]:
                    print(f"      - {item}")
                extra = len(report["details"][metric]) - 15
                if extra > 0:
                    print(f"      ... (+{extra} more)")

        if report["ratchet_improved"]:
            print("\nTip: metrics improved! Run with --update-baseline to lock in the gains.")
        print("\nRESULT:", "PASS" if report["passed"] else "FAIL")

    return 0 if report["passed"] else 1


if __name__ == "__main__":
    sys.exit(main())
