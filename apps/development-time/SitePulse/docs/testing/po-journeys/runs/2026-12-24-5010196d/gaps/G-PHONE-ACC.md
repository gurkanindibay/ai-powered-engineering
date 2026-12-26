# G-PHONE-ACC: accountant journeys on a phone

Build 744e6567, preset F5 (plus one auditor added through the API), 375x812, clock 2026-11-19. Role issue #1442.
Every step was walked at 375x812. The heating split (J-ACC-09) was walked as the manager, who owns it.

## Verdicts

| Journey | Phone verdict | Execution | Experience | What a phone user hits |
| --- | --- | --- | --- | --- |
| J-ACC-01 board | Works | 100 | 75 | 34 px filter chips (#1844) |
| J-ACC-02 close month | Works; wizard fits, buttons pinned at the bottom | 100 | 75 | Site name cut to "SitePuls..." (#1719), 30 px month chips (#1844) |
| J-ACC-03 closing pack | Works; download from the result and history | 100 | 71 | Per-flat rows are run-on text (#1844) |
| J-ACC-04 reopen | Request and auditor approval work | 80 | 54 | No pending state (#1744); board still says "kapatılabilir" after reopen (#1745); auditor list stale (#1843) |
| J-ACC-05 year close | Not testable: year cannot be closed on this data | - | - | Trial balance amounts break mid-number (#1840); ISO months (#1765) |
| J-ACC-06 finance desk | Works, long scroll | 100 | 64 | Payments listed twice (#1769); waiver asks for an unknown reference (#1842) |
| J-ACC-07 correction | Defect: blocked | - | - | 403 on the debt picker (#1780); paths text squeezed (#1841) |
| J-ACC-08 unit history | Partial: no per-flat view (#1742, #1785) | - | - | Receipt link in the journal answers 403 (#1754, commented); ghost rows under "Tahsilat" (#1753) |
| J-ACC-09 heating split | Accountant has no entry (#1796); manager flow fits up to the posting confirmation (not posted) | - | - | Typed Turkish date refused without a format (commented on #1796) |
| J-ACC-10 contacts | Works | 100 | 75 | Nothing new |

Execution for J-ACC-04: goal reached but the outcome had to be read from another account (20 of 40). Ledger health GREEN (5 passed, 0 failed, 7 need GUI journeys); no unexpected errors beyond the listed 403s.

Experience scores (findability, efficiency, forms, money, feedback, copy, layout): 01 = 5,4,4,4,4,4,3; 02 = 5,5,4,5,3,3,3; 03 = 5,4,4,3,4,4,3; 04 = 4,2,3,4,2,3,4; 06 = 5,3,3,4,4,4,2; 10 = 5,3,4,4,3,4,5.

## Screenshots
![trial balance](screens/G-PHONE-ACC-1.jpg)
![correction paths](screens/G-PHONE-ACC-2.jpg)
![per-flat rows](screens/G-PHONE-ACC-3.jpg)

## New issues
#1840 (High), #1841 (Medium), #1842 (High), #1843 (Medium), #1844 (Low).

## Checked and fine
Sign-in, profile, "Yetkilerim", close wizard, result screen, reopen form, correction form and its inline errors, journal rows and their expansion, budget and reserve reports, decision book, contacts.

## Ambiguities
- The profile shows "Geliştirici araçları" with an offline switch; taken as a test-build artefact ("Yalnızca geliştirme ve test derlemelerinde görünür").
- The soft keyboard cannot be simulated in a headless browser, so keyboard overlap was not checked.
