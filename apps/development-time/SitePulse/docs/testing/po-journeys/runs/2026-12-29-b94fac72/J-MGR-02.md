# J-MGR-02: invite residents and approve applications

**Execution 100/100 · Experience 75/100 · Quadrant: Ship-ready**

29 December 2026 · build b94fac72 · preset F4 · 1280x800 and 375x812.

## Goal

Invite residents with a link, share it, approve applications from the queue.

## Steps

1. Home > Davet Linki: link, 7-day note and expiry 26.11.2026. Copy tried (headless browser refuses the clipboard; the message says to copy by hand).
2. As applicant at 375px: tenant for A-1, the same application again (refused), owner for A-7, second owner for A-2, flat 99 (refused).
3. Approved the A-7 owner (temporary password shown) and the A-1 tenant (before/after preview, move-in 19.11.2026), rejected the second owner with a reason, checked Başvuru Geçmişi.
4. The new owner signed in: forced password change. A further application checked the phone queue.

## Result

Completed unaided. A-1 is tenant-occupied (owner occupancy closed 19.11, tenant from 19.11) with Ayşe Kaya still the owner; A-7 has an owner.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | owner and tenant approved, rejection recorded |
| Numbers | 30/30 | home ₺1.500,00 / ₺9.750,00, open ₺8.800,00 |
| Ledger | 15/15 | occupancy rows match the screens |
| Console/network | 15/15 | only the deliberate 409 / 400 refusals and the known dev/users 404 |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | "3 başvuru onay bekliyor" banner; Davet Linki sits far down the home page |
| Efficiency | 4 | two taps per decision |
| Form and error prevention | 4 | second owner cannot be approved; tenant preview |
| Money readability | 4 | no money in the flow |
| Feedback and states | 4 | every decision confirmed |
| Copy and language | 4 | plain Turkish; refusals name the reason |
| Accessibility and layout | 4 | phone queue and join form fit (screens/J-MGR-02-1.jpg) |

## Since the previous run

No findings were open for this journey; nothing regressed.

## Findings

None new.

## Ambiguities

- History dates the decisions 29.12.2026 (host clock) while the preset date is 19.11.2026. Treated as a test-clock effect.

## Not covered

WhatsApp hand-off (external site), clipboard content.

![Phone queue](screens/J-MGR-02-1.jpg)
