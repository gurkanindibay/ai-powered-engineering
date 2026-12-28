# J-MGR-02: invite residents and approve applications

**Execution 100/100 · Experience 71/100 · Quadrant: Ship-ready**

28 December 2026 · build 16f3ac15 · preset F4 · 1280x800 and 375x812.

## Goal

Invite residents with a link, share it, approve applications from the queue.

## Steps

1. Home > Davet Linki: the link appears, with a red "Davet bağlantısı alınamadı." toast over it (screens/J-MGR-02-1.jpg). Copy tried.
2. As applicant at 375px: tenant for A-1, the same application again, owner for A-7, second owner for A-2, flat 99.
3. Approved the A-7 owner (temporary password shown) and the A-1 tenant (before/after preview, move-in 19.11.2026), rejected the second owner with a reason, checked Başvuru Geçmişi.
4. The new owner signed in: forced password change.
5. Phone: pending banner and queue card.

## Result

Completed unaided. A-1 is now tenant-occupied with Ayşe Kaya still the owner.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | owner and tenant approved, rejection recorded |
| Numbers | 30/30 | home ₺1.500,00 / ₺9.750,00, open ₺8.800,00 |
| Ledger | 15/15 | pm_ledger_health GREEN |
| Console/network | 15/15 | only the deliberate duplicate (409) and unknown-flat (400) refusals and the known dev/users 404 |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | "1 başvuru onay bekliyor" banner; Davet Linki sits far down the home page |
| Efficiency | 4 | two taps per decision |
| Form and error prevention | 4 | second owner blocked on the card; before/after preview for the tenant |
| Money readability | 4 | no money in the flow |
| Feedback and states | 3 | error toast on a successful invite link |
| Copy and language | 4 | plain Turkish; refusals name the reason |
| Accessibility and layout | 4 | phone queue and join form fit (screens/J-MGR-02-3.jpg) |

## Since the previous run

Fixed: #1984 (tenant on an owner-occupied flat approved), #1986 T1-08 (re-submit says the application is already waiting), #2002 T3-09 (approval move-in date and link expiry in dd.MM.yyyy).

## Findings

- Medium (fact): "Davet Linki" shows "Davet bağlantısı alınamadı." although the request returned 200 and the dialog holds the link. Reproduced on two separate sign-ins.

## Suggestions

- Show the error only when no link was produced.

## Ambiguities

- History dates the decisions 28.12.2026 (host clock) while the preset date is 19.11.2026. Treated as a test-clock artefact.

## Not covered

- WhatsApp hand-off (external site), clipboard content (headless browser refuses clipboard access).

![Error toast over the invite link](screens/J-MGR-02-1.jpg)
![Application history](screens/J-MGR-02-2.jpg)
![Phone queue](screens/J-MGR-02-3.jpg)
