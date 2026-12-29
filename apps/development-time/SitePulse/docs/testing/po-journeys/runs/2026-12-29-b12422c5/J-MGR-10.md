# J-MGR-10: publish an announcement

**Execution 100/100 · Experience 82/100 · Quadrant: Ship-ready**

Build b12422c5 · preset F5 · 1280x800 and 375x812.

## Goal

Post an announcement to residents.

## Steps

1. Ana Sayfa, scrolled down > Duyuru Yayınla; empty submit, then title and text, publish.
2. Yayınlanan Duyurular > Düzenle, saved.
3. Published a second one on 375x812.
4. Signed in as the tenant of D:2 > Duyurular (375x812).

## Result

Both announcements reach the tenant, with a "2" badge on the home tile, and the edited text is shown. Publishing and editing confirm with a toast.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Visible to the resident |
| Numbers match | 30 / 30 | No money; text shown exactly |
| Ledger invariants | 15 / 15 | No ledger writes |
| Console and network | 15 / 15 | No errors on the journey steps |

## Experience score

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 3 | Button is below the fold, under the "Onay Bekleyen Başvurular" heading |
| Efficiency (UX-07) | 5 | Two fields, one button |
| Form and error prevention (UX-05, UX-11) | 4 | Inline required messages and counters; the messages stay after the fields are filled |
| Money readability (UX-08) | 4 | Not applicable |
| Feedback and states (UX-09) | 5 | "Duyuru yayınlandı" and "Duyuru güncellendi" |
| Copy and language (UX-10) | 5 | Clear Turkish |
| Accessibility and layout | 4 | Form subtitle wraps at 375 px (screen 1) |

## Since the previous run

- Fixed: the publish form subtitle is shown in full at 375 px (#2149 G1-4).
- Still open: the entry point is low on the home page.

## Findings

(Judgment, Low) "Başlık zorunludur." and "Duyuru metni zorunludur." stay under the fields after valid text is typed, until the next submit (same pattern as the project form in J-MGR-08).

## Suggestions

- Move "Duyuru Yayınla" out of the applications section, near the top.

## Ambiguities

- Publish dates are the server date (29.12.2026), not the simulated site date; decided: test-clock limitation.

## Screens

![Publish form at 375](screens/J-MGR-10-1.jpg)

![Tenant view at 375](screens/J-MGR-10-2.jpg)
