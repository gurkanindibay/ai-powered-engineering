# SitePulse journey retest, 24 December 2026

Build `80f612a447`, local instance, tested in the browser. Testing only: no product code was changed.

## Result

All 45 role journeys and the cross-role chain (#1445) were walked. Some steps could not run (see "Not tested").
**49 defects filed** between #1642 and #1692 (#1660 and #1682 are not part of this run). Journey summaries are comments on the role issues (#1440 to #1445).

### Fix first (critical)

| Issue | Problem |
|---|---|
| #1690 | A newly set up site cannot charge its first dues (503) until the server is restarted |
| #1683 | An audit finding is shown as reported by a resident of another site |
| #1668 | Resident home shows ₺0 and "no debt" while dues are overdue |
| #1654 | Collection workspace, reminders and legal notices address the wrong person |
| #1663 | A capital installment responsibility transfer can never be saved |

### By area

| Area | Issues |
|---|---|
| Money shown or booked wrongly | #1644 #1648 #1651 #1652 #1657 #1665 #1668 #1669 #1676 #1681 #1691 |
| Actions that fail or cannot be reached | #1642 #1643 #1662 #1663 #1664 #1667 #1677 #1680 #1690 |
| Privacy and attribution | #1654 #1665 #1673 (product decision) #1683 |
| Setup and residents | #1645 #1646 #1647 #1685 #1686 #1687 #1688 |
| Bank and collections | #1649 #1650 #1651 #1652 #1653 #1655 #1656 |
| Capital projects | #1657 #1658 #1659 #1671 |
| Test data | #1672 |

## Raw codes and English text

Filed: #1649, #1655, #1659, #1661, #1670, #1674, #1675, #1679, #1684, #1689, #1692.

Also seen, not filed separately:

- Percentages with a dot (`%16.7`, `%14.6`, `%29.3`), although #1621 fixed this on the Analiz screen.
- ISO dates in date fields, receipts, payment history, journal and heating periods (`2026-12-24`, `2026-09 · Kapalı`).
- "Sakin Ayrılışı (Move-Out / Tahliye)" and "Kiracı Girişi (Move-In)" titles.
- English title-transfer warnings; bank import help mentions MT940.
- English demo data ("Flat", "Exterior Facade Insulation"); capital CSV in English.
- `NOT_ON_UNIT` and `ALREADY_MEMBER_OF_UNIT` have no Turkish wording in the person eligibility messages (code reading).

Server error messages are English in the API, but the screens checked show Turkish.

## Ambiguous requirements (I decided and carried on)

Each line needs a product decision.

**Dues and status**
- Manager home counts new charges as "Geciken 7" while the dues screen says "Geciken (0)" and the statement says "not yet due".
- "Ödeyen / Geciken" chips and the tiles above them count differently.
- A charge created after its due date is treated as not yet due.
- A closed period card mixes frozen and live figures; an open overdue month shows "Otomatik kapanış 10.11.2026".
- A new, empty site shows "₺0 Güncel" with no setup guidance.
- A mid-year onboarded site: how its first fiscal year closes is undefined.
- An owner's advance on a tenant-occupied flat is never used; there is no "pay N months ahead".

**Residents and privacy**
- Contact consents default to "allowed" (KVKK).
- The owner does not see the tenant in the household list.
- No move-in or transfer date field, and no invite step.
- "Send message" is ticked by default.
- A reminder for a flat with only older debt: which month should it name?

**Accounts and sessions**
- Reloading the page signs the user out.
- Weak passwords are accepted.
- One-time password screens do not state the expiry (the site card does).

**Screens and wording**
- Date pickers default to the device date, not the server date.
- Flat labels vary: "A Blok 1", "A Blok D:1", "A-01".
- Error banners and the read-only notice stay across screens; form errors stay until resubmit.
- Several failures show only a generic message.
- "Arsa Payı x/1000" is fixed in code while data can be 1/24; installments show 33% (99% total).
- Capital balance is matched by the start of the period name; a heating due date before the period end is accepted.
- No edit, cancel or date fields for a new capital project.
- Management terms show read-only controls and an empty "Genel kurul zamanı" heading to the auditor.
- Receipt detail lacks date, method and flat; the auditor has no bank-line view there.
- The accountant has no per-flat history.
- A fallback IBAN is hard-coded in the dashboard code.
- "Test Kullanıcıları ile Hızlı Giriş" is on the login page (assumed test builds only).
- A site with no address shows ", İstanbul".

## Not tested

- File downloads in the later steps (receipt PDF and similar); some downloads were checked earlier.
- ACC-07 (blocked by a defect), AUD-02 (no finished fiscal year), AUD-05 assembly decisions and final statements (none in any test preset).
- Chain stages 5 to 7 on the new site: a month cannot be closed before it ends, which is correct.
- Heating approval with a complete set of readings.
- Exit with a remaining advance, WhatsApp and copy buttons, Google sign-in, adding a management company member.
- Closed platform-admin fixes: #1567, #1569 and #1612 were confirmed, and search, filter, totals and delete confirmation worked. #1568, #1570, #1571, #1572, #1591, #1592, #1596, #1598, #1599, #1600, #1611 and #1613 were not specifically rechecked.
- Bank feed screen (#1692) was found by reading code; no feed is configured.

## Test conditions that affect the results

- The local database user is a superuser, so row-level security was not in force. Tenant isolation was checked through the app and API only.
- To sign in as invited test users I set their passwords directly in the test database.
- #1690 was reproduced once; after it, the backend was restarted to continue.

## Managing journeys better

See [JOURNEY_MANAGEMENT_SUGGESTION.md](JOURNEY_MANAGEMENT_SUGGESTION.md): journeys as versioned files in the repository, one result file per run, GitHub issues only for defects.
