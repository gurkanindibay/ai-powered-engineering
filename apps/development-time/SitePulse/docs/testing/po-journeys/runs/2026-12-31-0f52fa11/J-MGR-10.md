# J-MGR-10: publish an announcement

**Execution 100/100 · Experience 89/100 · Quadrant: Ship-ready**

Build 0f52fa11 · preset F5 · 1280x800 and 375x812.

## Goal

Post an announcement to residents.

## Steps

1. Ana Sayfa, scrolled down > Duyuru Yayınla; empty submit, then title and text, publish.
2. Yayınlanan Duyurular > Düzenle, saved.
3. Published a second one on 375x812.
4. Signed in as the tenant of D:2 > Duyurular (375x812).

## Result

Both announcements reach the tenant, with a "2" badge on the home tile, and the edited text is shown with its edit time. Publishing and editing confirm with a toast. The required-field errors clear as soon as the fields are filled.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Visible to the resident |
| Numbers match | 30 / 30 | No money; text shown exactly |
| Ledger invariants | 15 / 15 | No ledger writes |
| Console and network | 15 / 15 | No errors on the journey steps |

## Experience score

| Dimension | 1-5 | Reason | To get 5 |
|---|---|---|---|
| Findability (UX-06) | 3 | Button is below the fold, under the "Onay Bekleyen Başvurular" heading (screen 1) | A "Duyurular" card or action near the top of the home page, outside the applications section |
| Efficiency (UX-07) | 5 | Two fields, one button | |
| Form and error prevention (UX-05, UX-11) | 5 | Inline required messages that clear, and counters | |
| Money readability (UX-08) | 5 | Not applicable | |
| Feedback and states (UX-09) | 5 | "Duyuru yayınlandı" and "Duyuru güncellendi" | |
| Copy and language (UX-10) | 5 | Clear Turkish | |
| Accessibility and layout | 4 | Edit date wraps beside the label at 375 px (screen 2) | Put the dates on their own line |

## Since the previous run

- Still open: the entry point is low on the home page.
- Money readability is scored 5 as not applicable (4 last run).

## Findings

None new.

## Ambiguities

- Publish dates are the server date (01.01.2027), not the simulated site date; decided: test-clock limitation.

## Screens

![Entry point under the applications heading at 375](screens/J-MGR-10-1.jpg)

![Tenant view at 375](screens/J-MGR-10-2.jpg)
