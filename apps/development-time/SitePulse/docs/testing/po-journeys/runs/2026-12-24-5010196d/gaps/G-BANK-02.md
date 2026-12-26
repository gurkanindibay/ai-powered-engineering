# G-BANK-02: MT940 upload

25 December 2026 · build 744e6567 · preset F9_RECON · Turkish UI · 1280×800 · Site Manager · coverage run (#1440).

## Goal

Import two consecutive weekly MT940 statements and post the payments.

## Steps taken

1. Set a fresh site to Halkbank (MT940) (setup by API).
2. Uploaded week 1 (`.sta`, no `//` references, two-line `:86:`), approved.
3. Uploaded week 2; opened the full screen; signed in again and uploaded it once more.

Click count: not counted separately (mixed path checks)

## Result

Parsing of credits, debits and multi-line narratives **works**; receipt ₺1.500,00 split ₺1.495,00 + ₺5,00 fee. Week 2: **defect, critical**: a new ₺1.500,00 payment from another flat is refused as a duplicate.

## Execution score

**30/100**: goal 0/40 (second week's payment cannot be posted), numbers 0/30, ledger 15/15, console 15/15.

## Experience score: 46/100, quadrant Rework

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | Same upload button |
| Efficiency | 4 | One tap approve |
| Form and error prevention | 1 | Real payment dropped, no override |
| Money readability | 2 | ₺1.500,00 shown as already paid |
| Feedback and states | 2 | Duplicate verdict is wrong |
| Copy and language | 3 | #1855 |
| Accessibility and layout | 4 | Readable |

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| Critical | fact | Lines without a bank reference are numbered by position, so later statements are refused | [#1835](https://github.com/gurkanindibay/ai-powered-engineering/issues/1835) |
| Low | fact | The import sheet does not mention `.sta` on its button | [#1855](https://github.com/gurkanindibay/ai-powered-engineering/issues/1855) |

## Suggestions

- Build the fallback id from date, amount and narrative; let the manager override a duplicate verdict.

## Ambiguities

- None.

## Screens

![New payment marked already uploaded](screens/G-BANK-02-1.jpg)

![Week 1 preview](screens/G-BANK-02-2.jpg)
