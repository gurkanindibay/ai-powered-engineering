# G-BANK-06: Duplicate upload

25 December 2026 · build 744e6567 · preset F9_RECON · Turkish UI · 1280×800 · Site Manager · coverage run (#1440).

## Goal

Upload the same statement twice.

## Steps taken

Uploaded the semicolon CSV again after approving, then assigned both copies of the unmatched line.

Click count: not counted separately (mixed path checks)

## Result

Approved lines: **works** (flagged 'ZATEN YÜKLENDİ'). Unmatched line: **defect** (stored twice). Server refuses the second posting with 409, but the screen reports success: **defect, critical**.

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| Critical | fact | 409 shown as success with a flat marked paid | [#1824](https://github.com/gurkanindibay/ai-powered-engineering/issues/1824) |
| High | fact | Unmatched line duplicated on re-upload | [#1825](https://github.com/gurkanindibay/ai-powered-engineering/issues/1825) |

## Suggestions

- Deduplicate on bank reference for every status.

## Ambiguities

- None.

## Screens

![Green success after a 409](screens/G-BANK-06-1.jpg)
