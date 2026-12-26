# Fix verification run: build 44b4e850

Date 2026-12-25 (UTC). Browser (headless Chromium), one isolated stack per the tester brief, desktop 1280x800
and 375x812 where noted. Test and file only; nothing was fixed. Merged since the previous run: #1806, #1808, #1809.

## Verdicts

| Issue | Subject | Verdict | New issue |
| --- | --- | --- | --- |
| #1646 | List, edit, withdraw announcements | FIXED | #1875 (UX) |
| #1667 | Fault reports readable and followed up | FIXED | #1875 (UX) |
| #1688 | Import phone optional, new-flat note | FIXED | #1870 |
| #1712 | Accrual charging ownerless flats | FIXED | #1871 |
| #1723 | Manager contact cut off at phone width | FIXED | |
| #1724 | English role name on sign-out | FIXED | |
| #1726 | Home "Geciken" counts not-yet-due flats | FIXED | |
| #1727 | Made-up IBANs | FIXED (client; empty state not reachable on screen) | |
| #1757 | Duplicate tax number message | FIXED | |
| #1762 | Company delete and VAT errors | FIXED | |
| #1766 | Auditor closed periods order | FIXED | |
| #1775 | Import result rows overlapping | FIXED | |
| #1792 | Internal scope code on registration | FIXED | |
| #1795 | Heating charge for an ownerless flat | PARTLY | #1874 |
| #1797 | Password field keeps one character | FIXED | #1873 |
| #1800 | Payer role default "Kiracı" | FIXED | |

15 FIXED, 1 PARTLY, 0 NOT FIXED. A verdict comment is on each issue.

## New findings

| Issue | Severity | Finding |
| --- | --- | --- |
| #1873 | High | A wrong current or temporary password on a change-password screen signs the user out |
| #1874 | Medium | Heating approval with an ownerless flat fails with only "İşlem gerçekleştirilemedi" |
| #1871 | Medium | Accrual confirmation omits just-added ownerless flats from "will not be charged" |
| #1870 | Low | Person import result shows `LAND_SHARE_DEFAULTED` |
| #1875 | Low | No new-report badge; announcement edit discards silently and shows no "edited"; long description cut on the status screen |

It is not established whether #1873 is new in this build or older.

## Screens

- [Announcements, 375](screens/V-1-announcements-375.jpg)
- [Resident fault status, 375](screens/V-2-fault-status-375.jpg)
- [Heating refusal](screens/V-3-heating-refusal.jpg)
- [Accrual warning missing C Blok](screens/V-4-accrual-warning-stale.jpg)
- [Internal code in import result](screens/V-5-import-internal-code.jpg)
- [Signed out after a wrong password](screens/V-6-wrong-password-signed-out.jpg)

## Notes

- Setup done outside the UI (not the step under test): clock changes; `virtual_iban` set to NULL (#1727); closed
  periods and the auditor account for #1766 (API and SQL); an expired temporary password for #1723; backend restarts
  after those SQL edits.
- #1727: with `virtual_iban` NULL the server loader generates an IBAN in memory and does not save it
  (`db/sync_loaders_core.rs`), so the screen still shows one.
- Ledger health after the #1712 accrual: GREEN (5 passed, 0 failed, 7 GUI-only).
- Console and HTTP errors seen: the known `/api/v1/dev/users` 404, expected 409s (duplicate company, heating), the
  401s of #1873, and a few 401s from leftover requests right after sign-out (not investigated).
- Smaller observations, not filed: an accrual where every flat is ownerless still opens an empty period with a success
  message (re-running after adding owners works); error toasts stay on screen after navigating away; before accrual the
  dues overview counted owned, newly imported flats among "boş daire tahakkuksuz"; skipped flats are written
  "A Blok D:7" before accrual and "A-7" after; the manual-collection date is shown as YYYY-MM-DD.
- Date fields on the heating form reject DD.MM.YYYY without a format hint (already #1796).

## Ambiguities (decided by the tester)

- #1688 asked for the same required fields in both places. Owner e-mail is still required by import only; accepted
  because the page states it and why.
- Whether a resident should be notified when a fault report changes status is not stated; treated as not required.
- Whether "never invent an IBAN" covers server-generated, unsaved IBANs is not stated; judged out of #1727's scope.
- "Geciken (eski dahil)" was checked against the definition written in #1726.

## Not tested

- The "no IBAN" empty state (not reachable on screen).
- A former tenant's debt collection from the period view (#1800 side path).
- Scheduled (automatic) accrual skipping ownerless flats, and ownerless flats in capital or supplementary charges.
- Staff notification log showing withdrawn announcements; the audit entry for a withdrawal.
- Most new screens in dark mode, keyboard only, or with enlarged text.
