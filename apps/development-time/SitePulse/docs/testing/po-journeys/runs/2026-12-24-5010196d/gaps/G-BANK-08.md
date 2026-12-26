# G-BANK-08: Very large file

25 December 2026 · build 744e6567 · preset F9_RECON · Turkish UI · 1280×800 · Site Manager · coverage run (#1440).

## Goal

Upload a 5.000 line CSV.

## Steps taken

Uploaded 375 KB; opened 'Eşleşmeyenler'.

Click count: not counted separately (mixed path checks)

## Result

**Defect, medium**: parsed in about 4 s and the list scrolls, but the save returns 413 and nothing is stored.

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| Medium | fact | Large statement not saved | [#1850](https://github.com/gurkanindibay/ai-powered-engineering/issues/1850) |

## Suggestions

- Save in batches.

## Ambiguities

- No stated file or row limit exists. I used 5.000 lines as a year of a large site.

## Screens

![Warning under 5000 rows](screens/G-BANK-08-1.jpg)
