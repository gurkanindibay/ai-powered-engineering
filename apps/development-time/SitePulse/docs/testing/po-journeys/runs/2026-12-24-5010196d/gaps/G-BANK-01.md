# G-BANK-01: CSV statement upload

25 December 2026 · build 744e6567 · preset F9_RECON · Turkish UI · 1280×800 and 375×812 · Site Manager · coverage run (#1440).

## Goal

Change the site account to a CSV bank (Akbank), upload a CSV statement, approve the matches.

## Steps taken

1. Uploaded a CSV to the Kuveyt Türk (Excel) account: refused with a clear message.
2. Changed the account to Akbank on the statement page (password step-up).
3. Uploaded a semicolon UTF-8 CSV (5 lines), approved 3 matches.
4. On a fresh site uploaded the same data as a quoted comma CSV and approved. Checked the summary at 375×812.
5. Ledger health on the used sites: GREEN.

Click count: not counted separately (mixed path checks)

## Result

Semicolon CSV: **works** (3 matched, 1 unmatched, 1 expense, ₺5.250,00). Quoted comma CSV: **defect, critical** (₺1.500,00 posted as ₺18,11). Account change: saves, screen stays on the old bank.

## Execution score (semicolon path)

**80/100**: goal 40/40, numbers 10/30 (preview and posting differ for A-3), ledger 15/15, console 15/15 (only the expected step-up 403 and my own mistyped IBAN).

## Experience score (semicolon path): 39/100, quadrant Rework

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 3 | Bank account is only reachable through the statement page |
| Efficiency | 3 | Account change then reopen to see it |
| Form and error prevention | 2 | IBAN reason hidden (#1828) |
| Money readability | 2 | Preview differs from posting |
| Feedback and states | 2 | False message claim; stale card |
| Copy and language | 3 | #1855 |
| Accessibility and layout | 3 | Overlapping rows (#1775) |

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| Critical | fact | Quoted comma CSV reads the date as the amount and posts it | [#1836](https://github.com/gurkanindibay/ai-powered-engineering/issues/1836) |
| High | fact | 'Message sent' claimed, nothing sent | [#1826](https://github.com/gurkanindibay/ai-powered-engineering/issues/1826) |
| Medium | fact | Card keeps the old bank after the change | [#1827](https://github.com/gurkanindibay/ai-powered-engineering/issues/1827) |
| Medium | fact | IBAN refusal shown as 'try again' | [#1828](https://github.com/gurkanindibay/ai-powered-engineering/issues/1828) |
| High | fact | A-3 preview shows debt, ₺1.500,00 posted to advance (known) | [#1774](https://github.com/gurkanindibay/ai-powered-engineering/issues/1774) |
| High | fact | Rows painted over the sheet buttons, also at 375px (known) | [#1775](https://github.com/gurkanindibay/ai-powered-engineering/issues/1775) |
| Low | fact | Sheet ignores the configured bank; expense tile says 'Aidattan Düşüldü' | [#1855](https://github.com/gurkanindibay/ai-powered-engineering/issues/1855) |

## Suggestions

- Parse CSV with quote support and never guess amounts.
- Show the value date on each preview row.

## Ambiguities

- Which CSV dialects must be accepted? I judged that a quoted comma export is a normal file.

## Screens

![₺18,11 pre-ticked for approval](screens/G-BANK-01-1.jpg)

![Old bank after saving Akbank](screens/G-BANK-01-2.jpg)

![375px summary](screens/G-BANK-01-3.jpg)
