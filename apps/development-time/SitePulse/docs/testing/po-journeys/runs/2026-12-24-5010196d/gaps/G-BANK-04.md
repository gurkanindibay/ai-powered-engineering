# G-BANK-04: Bank webhook feed

25 December 2026 · build 744e6567 · preset F9_RECON · Turkish UI · 1280×800 · Site Manager · coverage run (#1440).

## Goal

Receive transfers from the bank feed and work the result on screen.

## Steps taken

1. Sent signed requests (header `x-sitepulse-signature`, hex HMAC-SHA256 of the raw body) as setup: virtual IBAN hit, replay, same id with other content, unknown sender to the main IBAN, stranger to a flat's virtual IBAN, owner with 'demirbaş' note, USD, bad signature.
2. On screen: Canlı Kasa, a receipt, then 'Eşleştirmeyi Çöz' and assigned the unmatched ₺250,00 to A-5.

Click count: not counted separately (mixed path checks)

## Result

Delivery rules **work**: CLEARED, DUPLICATE_IGNORED, 409, UNMATCHED, 422, 401; the unmatched transfer could be resolved. **Defects** in money placement and the stale card.

## Execution score

**80/100**: goal 40/40, numbers 10/30, ledger 15/15, console 15/15.

## Experience score: 54/100, quadrant Rework

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | Banner and badge point to the unmatched item |
| Efficiency | 4 | Three taps to assign |
| Form and error prevention | 3 | Confirmation before assigning |
| Money readability | 2 | Stale card, advance with open debt |
| Feedback and states | 2 | False message claim |
| Copy and language | 3 | #1778 |
| Accessibility and layout | 4 | Readable |

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| High | fact | ₺500,00 to a flat with ₺1.500,00 overdue goes wholly to advance (comment added) | [#1774](https://github.com/gurkanindibay/ai-powered-engineering/issues/1774) |
| Medium | fact | Canlı Kasa card stale after webhook arrivals (comment added) | [#1776](https://github.com/gurkanindibay/ai-powered-engineering/issues/1776) |
| High | fact | Manual assignment claims a message was sent | [#1826](https://github.com/gurkanindibay/ai-powered-engineering/issues/1826) |
| Low | fact | Tenant called 'Ev sahibine' (known) | [#1778](https://github.com/gurkanindibay/ai-powered-engineering/issues/1778) |

## Suggestions

- Flag on the manager's screen any receipt that went to advance while the flat still owes.

## Ambiguities

- An owner's transfer saying 'demirbaş katkı' settled the operating dues; only tenants' capital notes are held for review. I judged this acceptable and did not file it.

## Screens

![Whole payment to advance](screens/G-BANK-04-1.jpg)

![Feed result](screens/G-BANK-04-2.jpg)
