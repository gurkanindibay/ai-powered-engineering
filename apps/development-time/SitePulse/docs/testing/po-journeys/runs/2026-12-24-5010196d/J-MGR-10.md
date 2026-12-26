# J-MGR-10: publish an announcement

**Execution 100/100 · Experience 71/100 · Quadrant: Ship-ready**

24 December 2026 · build 5010196d · preset F5 · Turkish UI · 1280×800 and 375×812 · agentic product-owner retest (#1440).

## Goal

Compose a site announcement and see it go live for residents.

## Steps taken

1. Ana Sayfa > scroll > Duyuru Yayınla.
2. Tried empty, then filled title and text, published.
3. Signed in as a tenant and opened Duyurular (375px and desktop).

Click count: 3 plus typing

## Result

Goal completed: the tenant sees the announcement. The manager gets no confirmation and no list (#1646, open).

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Published and visible to the resident |
| Numbers match | 30 / 30 | No money involved; content shown exactly |
| Ledger invariants | 15 / 15 | No ledger writes |
| Console and network | 15 / 15 | No unexpected errors |

## Experience score

| Dimension | 1-5 | Reason (screen or tree evidence) |
|---|---|---|
| Findability (UX-06) | 3 | Button sits under the applications header, below the fold (screen 1) |
| Efficiency (UX-07) | 5 | Two fields and one button |
| Form and error prevention (UX-05, UX-11) | 4 | Required messages and counters |
| Money readability (UX-08) | 4 | Not applicable to money; date shown |
| Feedback and states (UX-09) | 2 | No confirmation, no published list (screen 2) |
| Copy and language (UX-10) | 5 | Clear Turkish |
| Accessibility and layout (UX-01..04, 12) | 4 | Good at 375px |

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| Low | fact | No success message, no list/edit/withdraw | #1646 (open, comment added) |

## Verified from earlier runs

- Required-field validation with Turkish messages
- Resident sees the announcement with date

## Suggestions

- Toast plus an announcement list with edit and withdraw.
- Offer 'Duyuru' near the top of the home page.

## Ambiguities

- Should announcements also send a notification or be targeted to owners/tenants?

## Screens

![Home after publishing: no confirmation](screens/J-MGR-10-1.jpg)

![Resident view](screens/J-MGR-10-2.jpg)
