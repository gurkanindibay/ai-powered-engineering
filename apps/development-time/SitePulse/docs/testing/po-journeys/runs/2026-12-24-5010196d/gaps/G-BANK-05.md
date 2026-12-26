# G-BANK-05: Malformed files

25 December 2026 · build 744e6567 · preset F9_RECON · Turkish UI · 1280×800 · Site Manager · coverage run (#1440).

## Goal

Check that bad files are refused or explained.

## Steps taken

Uploaded an empty CSV, binary bytes named .csv, a corrupt .xlsx, a CSV with bad amounts and dates, an MT940 with month 13 and a dot amount.

Click count: not counted separately (mixed path checks)

## Result

Empty, binary and corrupt files: **works** (refused, nothing stored). Bad lines inside a readable file: **defect** (critical and high).

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| Critical | fact | Unreadable amounts (`1500.00 TL`, `2,250.00`, text, `0,00`, blank) become ₺18,11 (comment added) | [#1836](https://github.com/gurkanindibay/ai-powered-engineering/issues/1836) |
| High | fact | Dropped lines are not listed; 31.02 and month 13 become other dates | [#1847](https://github.com/gurkanindibay/ai-powered-engineering/issues/1847) |

## Suggestions

- List rejected lines with line number and reason.
- Check MT940 opening and closing balances; a cut file would be accepted today (not tested with a cut file).

## Ambiguities

- None.

## Screens

![Seven 'matches' from two readable amounts](screens/G-BANK-05-1.jpg)

![MT940 with a silently dropped line](screens/G-BANK-05-2.jpg)
