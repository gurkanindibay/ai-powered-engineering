# J-MGR-02: invite residents and approve applications

**Execution 65/100 · Experience 68/100 · Quadrant: Rework**

26 December 2026 · build 5cb020f8 · preset F4 · 1280x800 and 375x812.

## Goal

Invite residents with a link, share it, approve applications from the queue.

## Steps

1. Home > Davet Linki (bottom of home): copied the link, opened WhatsApp share.
2. As applicant (second browser, 375px): owner for A-7, tenant for A-1, second owner for A-2, then a duplicate and flat 99.
3. Approved the A-7 owner (temporary password shown), rejected the second owner with a reason, checked Başvuru Geçmişi.
4. Tried to approve the A-1 tenant: failed.
5. New owner signed in: forced password change.

Manager click path about 10.

## Result

Partly completed: the tenant application cannot be approved.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 20/40 | owner approved, rejection done, tenant approval fails |
| Numbers | 30/30 | home ₺1.500,00 / ₺9.750,00, open ₺8.800,00 |
| Ledger | 15/15 | pm_ledger_health GREEN |
| Console/network | 0/15 | unexpected 409 on registration/approve |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | invite at the bottom of home; new banner for pending applications |
| Efficiency | 4 | two taps per decision |
| Form and error prevention | 4 | second owner blocked on the card; before/after preview for tenant |
| Money readability | 4 | no money in the flow |
| Feedback and states | 2 | approval promised then refused with a generic toast (T1-07); duplicate message wrong (T1-08) |
| Copy and language | 4 | plain Turkish |
| Accessibility and layout | 4 | phone queue and join form fit (screens/J-MGR-02-2.jpg) |

## Since the previous run

Fixed: #1747 preview and move-in date (but see T1-07), #1749 (banner, history), block label consistent. #1748 (reload) now ends on login and returns to the same page.

## Findings

T1-07 (High), T1-08 (Medium).

## Suggestions

- Fix the tenant approval, or route the card to the move-in flow with the reason.

## Ambiguities

- Is reload signing out intended? Treated as designed (#1798 fix adds notice and return target).

## Not covered

- Real WhatsApp hand-off (wa.me blocked), clipboard content.

![Queue](screens/J-MGR-02-1.jpg)
![Phone queue](screens/J-MGR-02-2.jpg)
