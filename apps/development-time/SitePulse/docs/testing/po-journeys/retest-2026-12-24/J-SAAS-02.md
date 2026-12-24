# J-SAAS-02: give the manager credentials and renew an expired temporary password

Build 5010196d, SaaS admin then the new site manager, 1280x800 and 375x812, new site "PO Test Çınar Sitesi". Simulated clock moved from 2026-09-01 to 2026-09-06. Role issue #1444.

**Goal:** the manager gets in, also after the first temporary password has expired.

## Steps
1. Card, "Şifre Yenile", confirm, step-up password (blank, wrong, right), one-time screen.
2. Old temporary password is refused at sign-in.
3. Clock past expiry: the renewed password is refused with "Geçici şifrenizin süresi doldu. Platform yöneticisinden yeni bir geçici şifre isteyin."
4. Admin sees "Süresi doldu" on the card and renews (375 px).
5. Manager signs in, is sent to `#/change-password`, sets a password (short and mismatched values refused) and lands on `#/manager/home` of their own empty site.

Renewal takes 4 clicks (card, confirm, field, verify) plus "Tamam".

**Result:** goal completed unaided.

## Scores
Execution **100** (goal 40, numbers 30: new site shows 0 flats and ₺0,00, ledger 15, no unexpected errors 15: the 401/403 responses were deliberate).
Experience **89**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Status, expiry date and "Şifre Yenile" on the card |
| efficiency | 5 | Short flow |
| form_and_error_prevention | 5 | Confirmation explains the effect, step-up, inline checks |
| money_readability | 5 | No money in the flow beyond the card's zero totals |
| feedback_and_states | 5 | Clear expired, wrong and success states ([1](screens/J-SAAS-02-1.jpg)) |
| copy_and_language | 4 | "SaaS Platform Admin" on sign-out (#1724) |
| accessibility_and_layout | 3 | Manager e-mail cut off on phone ([2](screens/J-SAAS-02-2.jpg), #1723) |

## Verified fixes
- #1590 status and expiry on the card: fixed. #1591 duplicate/stale login error: fixed. #1592 403 before step-up: fixed. #1568 copy, mask and one-time warning on renewal: fixed ([3](screens/J-SAAS-02-3.jpg)).

## Findings
- #1723 (bug, Medium, fact): e-mail truncated on the phone card.
- #1724 (regression of #571, Low, fact): English role name on sign-out.
- The one-time screen still omits the expiry date (in #1708).

## Suggestions
- One "copy login instructions" button (address, e-mail, password, expiry).
- Offer "Şifre Yenile" directly from the expired badge.

## Ambiguities
- Expiry shows as "04.09.2026 00:00", about three days after issue. Whether the policy is whole days or 72 hours is not stated; assumed whole days.
