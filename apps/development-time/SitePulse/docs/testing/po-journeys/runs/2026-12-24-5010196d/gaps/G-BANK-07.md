# G-BANK-07: Windows-1254 encoding

25 December 2026 · build 744e6567 · preset F9_RECON · Turkish UI · 1280×800 and 375×812 · Site Manager · coverage run (#1440).

## Goal

Upload a Turkish Windows-1254 CSV.

## Steps taken

Uploaded the file, opened the full screen at 1280×800 and 375×812. Did not approve.

Click count: not counted separately (mixed path checks)

## Result

**Defect, high**: Turkish letters become U+FFFD, the sender name is lost, no warning. Amounts and flat numbers are still read.

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| High | fact | Broken Turkish letters stored in records | [#1838](https://github.com/gurkanindibay/ai-powered-engineering/issues/1838) |

## Suggestions

- Fall back to Windows-1254.

## Ambiguities

- None.

## Screens

![Mojibake descriptions](screens/G-BANK-07-1.jpg)
