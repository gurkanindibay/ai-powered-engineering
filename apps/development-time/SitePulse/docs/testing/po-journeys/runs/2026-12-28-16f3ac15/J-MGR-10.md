# J-MGR-10: publish an announcement

**Execution 100/100 · Experience 82/100 · Quadrant: Ship-ready**

Build 16f3ac15 · preset F5 · 1280x800 and 375x812.

## Goal

Post an announcement to residents.

## Steps

1. Ana Sayfa, scrolled down > Duyuru Yayınla; empty submit, then title and text, publish.
2. Yayınlanan Duyurular > Düzenle, saved.
3. Published a second one on 375x812.
4. Signed in as the tenant of D:2 > Duyurular.

Clicks: 3 plus typing.

## Result

Both announcements reach the tenant, with a "2" badge on the home tile. Publishing and editing both confirm with a toast.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Visible to the resident |
| Numbers match | 30 / 30 | No money; text shown exactly |
| Ledger invariants | 15 / 15 | No ledger writes |
| Console and network | 15 / 15 | Only the dev-users 404 on the login page |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 3 | Button is below the fold, under the "Onay Bekleyen Başvurular" heading (screen 1) |
| Efficiency (UX-07) | 5 | Two fields, one button |
| Form and error prevention (UX-05, UX-11) | 4 | Inline required messages and counters |
| Money readability (UX-08) | 4 | Not applicable |
| Feedback and states (UX-09) | 5 | "Duyuru yayınlandı" and "Duyuru güncellendi" |
| Copy and language (UX-10) | 5 | Clear Turkish |
| Accessibility and layout | 4 | Good at 375 px |

## Since the previous run

- Fixed: success message after publishing (T2-12).
- Still open: entry point is low on the home page.

## Findings

None new.

## Suggestions

- Move "Duyuru Yayınla" out of the applications section, near the top.

## Ambiguities

- No notification or owner/tenant targeting.

## Screens

![Published at 375](screens/J-MGR-10-1.jpg)

![Tenant view](screens/J-MGR-10-2.jpg)
