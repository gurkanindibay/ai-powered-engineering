# G-PHONE-MGR: site manager journeys on a phone

Build 744e6567. Role: site manager. Viewport 375x812 (worst screens also 320x640). Presets F0, F4, F5, F7, F9_RECON, F8_CAPITAL. Role issue #1440.
Setup was done with the seed and clock scripts; every step under test was done in the browser. Client date is 2026-12-25, server clock 2026-11-19 (artefact).
Verdicts: works / defect / blocked. Known findings of the first run are only named, not re-reported.

## J-MGR-01 First setup

| Path | Verdict | Note |
|---|---|---|
| Empty home, house type with ₺1.500,50 | works | also at 320 |
| Block with 3 flats | works | success message shown |
| CSV import, check and commit (1 of 2 rows) | works | row errors readable; template columns are English |
| Accrual dialog | works | |
| New resident form | defect | #1834 |
| People directory | defect | #1833 |

## J-MGR-02 Invite and approve residents

| Path | Verdict | Note |
|---|---|---|
| Invite link page | works | at 320 "WhatsApp ile Paylaş" breaks mid-word (noted on #1844) |
| Join form, two applications | works | "Daire No" truncates at 320 |
| Queue, approve, credential page | works | |
| Reject with reason | works | success message, counter goes to 0 |

## J-MGR-03 Monthly collection overview

| Path | Verdict | Note |
|---|---|---|
| Dashboard and aging figures | works | overdue ₺4.567,50, advance ₺1.250,00, open ₺11.117,50; after ₺1.522,50 cash ₺3.045,00 / ₺9.595,00 |
| Single reminder | works | |
| Bulk reminder | defect | #1822 |

## J-MGR-04 Record a payment

| Path | Verdict | Note |
|---|---|---|
| Collection form, closed period notice, submit with keyboard height | works | 375 and 320 |
| Receipt page | works | known #1760, #1761 |

## J-MGR-05 Bank statement

| Path | Verdict | Note |
|---|---|---|
| Sample download, import, preview, assign, approve 2 matches (₺26.500,00) | works | |
| Matched list layout | defect | known #1775; tiny nested scroll at 320 |

## J-MGR-06 Move-out, tenant change

| Path | Verdict | Note |
|---|---|---|
| Move-out page | works | debt ₺3.122,50 shown |
| Tenant change with a new person, completed | works | debt not shown on the form (known #1790) |
| Flat history, virtual IBAN, account statement | works | amounts readable; IBAN wraps at 320 |

## J-MGR-07 Ownership transfer

| Path | Verdict | Note |
|---|---|---|
| Form, new buyer, password step, sale | works | known #1801 (message stays on the next page) |
| Remaining instalment responsibility request | defect | not saved; #1857 (comment added) |

## J-MGR-08 Capital project

| Path | Verdict | Note |
|---|---|---|
| Project header buttons | defect | #1856 |
| Accrual confirm page, project wizard (not submitted) | works | "6 Taksit" chip clipped |
| Instalment plan, owners and progress payment tabs | works | headings truncated (noted on #1856) |
| Progress payment form | works | over-balance payment refused with a clear Turkish message (409); a successful payment was not possible (nothing collected) |
| Trial balance ("Defter") | defect | #1845 (same as #1840) |

## J-MGR-09 Collections and legal

| Path | Verdict | Note |
|---|---|---|
| Collection workspace, legal confirm, dunning policy | works | |
| Ihtarname debt picker, preview, PDF download | works | |
| Payment promise and instalment plan forms | defect | #1852; typed user id is known #1802 |

## J-MGR-10 Announcement

| Path | Verdict | Note |
|---|---|---|
| Form at 320 and with keyboard height | works | no success message or list (known #1646) |

## J-MGR-11 Undo a payment

| Path | Verdict | Note |
|---|---|---|
| Receipt, reason, password, reversal | works | TAH-2026-000010 reversed as IAD-2026-000001, message shown |
| How the reversal is listed | defect | known #1804 (still "+₺1.522,50" and English "Reversal of") |

## J-MGR-12 Directory and flat actions

| Path | Verdict | Note |
|---|---|---|
| Directory, person card, role buttons, jump to flat | works | known #1805, #1816 |
| "Daireyi sil" | defect | #1829; also #1837 (another flat and its debt disappear) |

## Scores (only where a whole task was completed)

| Journey | Execution | Experience | Quadrant |
|---|---|---|---|
| J-MGR-01 | 100 | 64 | Works but painful |
| J-MGR-02 | 100 | 71 | Ship-ready |
| J-MGR-03 | 100 | 68 | Works but painful |
| J-MGR-04 | 100 | 68 | Works but painful |
| J-MGR-05 | 100 | 54 | Works but painful |
| J-MGR-06 | 100 | 68 | Works but painful |
| J-MGR-07 | 80 | 61 | Rework |
| J-MGR-08 | not scored | not scored | |
| J-MGR-09 | 100 (ihtarname) | 57 | Works but painful |
| J-MGR-10 | 100 | 68 | Works but painful |
| J-MGR-11 | 100 | 68 | Works but painful |
| J-MGR-12 | 70 | 39 | Rework |

Ledger check (`pm_ledger_health.py check`) on all six sites: 5 invariants passed, 0 failed, 7 need a GUI journey.
Console and network: only the dev-users 404 and WebGL warnings, plus the 403 password step-ups and the 409 refusals named above.
No keyboard or scroll trap was found.

## Issues filed

#1821, #1822, #1823 (High), #1829 (High), #1833, #1834, #1837 (Critical), #1845 (High, duplicate of #1840), #1852, #1856 (High).
Comments on #1844 (small targets, truncation), #1845, #1856, #1857.

## Screenshots

- [A flat and its debt missing after deleting another flat](screens/G-PHONE-MGR-1.jpg)
- [Trial balance wraps amounts at 320](screens/G-PHONE-MGR-2.jpg)
- [Capital project screen, button off screen](screens/G-PHONE-MGR-3.jpg)

## Ambiguities

- The kebab "Nakit / Manuel Tahsilat" lists only flats that owe for the shown month; flats with only older debt are reached from their card. Intended or not is unclear.
- The open debt differs between the bank match card (₺1.512,50) and the flat picker (₺1.515,00); neither shows its as-of date.
- "Kalan: ₺0,00" in the distribution preview means the remainder after this payment.

## Not tested

- A successful progress (hakediş) payment and submitting the new project wizard.
- Real devices, on-screen keyboard (only a 375x420 window), native share and file pickers, real e-mail or SMS.
