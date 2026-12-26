# G-BANK-03: Pasted statement text

25 December 2026 · build 744e6567 · preset F9_RECON · Turkish UI · 1280×800 · Site Manager · coverage run (#1440).

## Goal

Paste bank rows and match them.

## Steps taken

1. Opened the statement page from Canlı Kasa > 'Ekstre Yükle / Eşleştir'.
2. Typed four lines into 'Ekstre içeriği' and pressed 'Ekstre Ayrıştır & Daireleri Eşleştir'. Did not approve.

Click count: not counted separately (mixed path checks)

## Result

**Defect, critical**: the line starting with a date is read as ₺18,11; the line ending '1500 TL' vanishes; dates become today. The two other lines parse correctly.

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| Critical | fact | Date read as amount in pasted text (comment added) | [#1836](https://github.com/gurkanindibay/ai-powered-engineering/issues/1836) |
| High | fact | Unreadable line dropped silently | [#1847](https://github.com/gurkanindibay/ai-powered-engineering/issues/1847) |
| Low | judgment | Paste is not offered on the import sheet | [#1855](https://github.com/gurkanindibay/ai-powered-engineering/issues/1855) |

## Suggestions

- Show 'x of y lines read' and list the rest.

## Ambiguities

- A pasted line with no date has no way to tell this month's dues from last month's identical text; it gets an id from its text, so next month it would look like a duplicate. I did not file this separately.

## Screens

![₺18,11 for a ₺1.500,00 row](screens/G-BANK-03-1.jpg)
