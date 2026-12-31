# J-MGR-02: invite residents and approve applications

**Execution 100/100 · Experience 82/100 · Quadrant: Ship-ready**

1 January 2027 · build 0f52fa11 · preset F4 · 1280x800 and 375x812.

## Goal

Invite residents with a link, share it, approve applications from the queue.

## Steps

1. Home > Davet Linki: link, 7-day note, expiry 26.11.2026; copy tried.
2. As applicant at 375 px: tenant for A-1, the same again (refused), owner for A-7, second owner for A-2, flat 99 (refused).
3. Home "3 başvuru onay bekliyor": approved the A-7 owner (temporary password shown) and the A-1 tenant (before/after preview, move-in 19.11.2026), rejected the second owner with a reason, checked Başvuru Geçmişi.
4. The new owner signed in, was forced to change the password and reached Dairem. One more application checked the phone home and queue.

## Result

Completed unaided. A-1 is tenant-occupied (owner occupancy closed 19.11, tenant from 19.11) with Ayşe Kaya still the owner; A-7 has an owner. Three decisions took 9 clicks from home.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | owner and tenant approved, rejection recorded |
| Numbers | 30/30 | home ₺1.500,00 / ₺9.750,00, open ₺8.800,00 |
| Ledger | 15/15 | occupancy rows match the screens |
| Console/network | 15/15 | only the deliberate refusals and the known dev/users 404 |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 5 | pending banner and Davet Linki at the top of home (screens/J-MGR-02-1.jpg) |
| Efficiency | 4 | each approval ends on a full page that needs "Tamam" |
| Form and error prevention | 4 | tenant preview (screens/J-MGR-02-2.jpg); the owner of a vacant flat is approved on one tap |
| Money readability | 4 | no money in the flow; home "Kalan Borç ₺8.800,00" beside "₺1.500,00 / ₺9.750,00" does not say it includes older debt |
| Feedback and states | 5 | credential page, counter, toast and history |
| Copy and language | 4 | "Onaylamak dairenin sakin kaydını güncelleyebilir" is vague |
| Accessibility and layout | 4 | phone queue fits (screens/J-MGR-02-3.jpg); single-choice role chips are exposed as checkboxes |

## What would make each score a 5

- Efficiency: approve from the card and show the password in a sheet that returns to the queue.
- Form and error prevention: the same before/after confirmation for an owner approval.
- Money readability: label the home figure "Kalan Borç (eski borçlar dahil)".
- Copy and language: say what will change ("Bu kişi dairenin kiracısı olarak kaydedilecek").
- Accessibility and layout: expose "İkamet Rolü" as a radio group.

## Closed findings verified

| Item | Verdict | Seen |
|---|---|---|
| #2225 UX4-3 | FIXED | "Davet Linki" sits directly under the panel title at 1280 and 375 px |

## Findings

None new.

## Ambiguities

- History dates the decisions 01.01.2027 (host clock) while the preset date is 19.11.2026. Treated as a test-clock effect.
- Units show the types "Flat" and "Large flat". Treated as preset data.

## Not covered

WhatsApp hand-off (external site), clipboard content (the headless browser refuses the clipboard; the screen said so).

![Home with the pending banner](screens/J-MGR-02-1.jpg)
![Tenant approval preview](screens/J-MGR-02-2.jpg)
![Phone queue](screens/J-MGR-02-3.jpg)
