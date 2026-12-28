# Journey rerun 2026-12-28, build 16f3ac15

All 45 journeys walked in headless Chromium by six parallel testers, desktop 1280x800 and key screens at 375x812.

| | 2026-12-26 (5cb020f8) | 2026-12-28 (16f3ac15) |
| --- | --- | --- |
| Overall UX grade (/100) | 75 | 79 |
| Execution (/100) | 92 | 97 |
| Ship-ready | 32 | 36 |
| Works but painful | 4 | 5 |
| Looks fine but broken | 2 | 2 |
| Rework | 7 | 2 |

Scores come from six different tester agents, so small changes between runs are within judgement noise.

## Fix first

- #2077: capital collection books the money against another owner's instalment.
- #2078: bank approval preview does not match what is posted.
- #2079: flats with open capital debt read as having none.

All new findings are grouped, with a working order, in #2095.

## Closed findings verified on screen

**Fixed (43):** #1726 #1728 #1730 #1731 #1732 #1734 #1735 #1736 #1737 #1738 #1739 #1742 #1968 #1969 #1970 #1971 #1972 #1973 #1974 #1975 #1976 #1977 #1978 #1979 #1980 #1981 #1982 #1983 #1984 #1986 #1987 #1988 #1989 #1990 #1991 #1995 #1996 #1997 #1998 #1999 #2000 #2004 #2005

| Earlier issue | Verdict | Follow-up |
| --- | --- | --- |
| #2001 | not fixed | #2086 |
| #2006 | not fixed | #2094 |
| #1727 | partly fixed | #2082 |
| #1741 | partly fixed | #2084 |
| #1743 | partly fixed | #2087 |
| #1985 | partly fixed | #2080 |
| #1992 | partly fixed | #2087 |
| #1993 | partly fixed | #2088 |
| #1994 | partly fixed | #2088 |
| #2002 | partly fixed | #2088, #2086 |
| #2003 | partly fixed | #2088, #2087 |

#2005 is counted as fixed: one of its error messages could not be reached.

## How far to trust this

- Verdicts are the testers' on-screen observations. The coordinator cross-checked only the three High findings against the code.
- Some testers reached states through API calls or edits in their own test database (activation tokens, passwords, a fiscal-year status, a removed IBAN); their reports say where.
- One unconfirmed observation was not filed: an ownership transfer sent with the old `new_owner_*` fields returns 200 but raises no capital split (API only).

## Not tested

- Tester 1: #2002 T5-06 auditor audit-log wording: F10 seed gives no auditor persona and it is outside tester 1 journeys
- Tester 1: WhatsApp hand-off, e-mail delivery, clipboard copy (headless)
- Tester 1: PDF downloads
- Tester 1: CSV/MT940 bank import, bank feed and webhook paths
- Tester 1: Reversal of accrued capital dues
- Tester 2: T1-08/T3-09 approval of an application on a vacant flat (approve disabled because tenant exists; date format seen)
- Tester 2: Real e-mail/SMS delivery
- Tester 2: Audit detail as SaaS admin (T6-05 checked as site manager)
- Tester 2: 375x812 pass of the capital audit CSV download
- Tester 3: Real provider tab return (approval sent by HTTP)
- Tester 3: Real Google sign-in (test stub only)
- Tester 3: Year-end wizard itself (only who is offered it)
- Tester 3: #1727 'no IBAN' UI state (server always fills one)
- Tester 3: Seller-pays and reassignment queues' requester label (only exit-advance queue checked)
- Tester 4: T3-12 (#1982): tenant Google sign-in not available on the local stack. J-RES-09 confirmed with the Google stub that the linked tenant reaches home without a 403, so #1982 counts as fixed; real Google sign-in is still unverified.
- Tester 5: T1-17 (#2002): exit-advance requester label, manager "Borç yok" wording and tenant date field not reached on screen
- Tester 5: T3-09 (#2002): tenant application approval "Taşınma Tarihi" format
- Tester 5: T6-09 (#2005): error text for an unconfigured bank connection
- Tester 5: T6-08: not seen
- Tester 5: J-AUD-06 receipt screen at 375px (list checked at 375)
- Tester 6: #1992 T4-13
- Tester 6: #1993 T4-01
- Tester 6: expense and late-fee waiver
- Tester 6: moved-out tenant access
- Tester 6: #1973/#1980/#1990 at 375x812
