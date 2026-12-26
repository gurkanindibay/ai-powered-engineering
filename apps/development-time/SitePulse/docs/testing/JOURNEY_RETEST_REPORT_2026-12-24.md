# SitePulse journey retest, 24 December 2026

Build `80f612a447`, local instance, tested in the browser. Testing only: no product code was changed.

## Result

All 44 role journeys and the cross-role chain (#1445) were walked. Some steps could not run (see "Not tested").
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

Eight issues that are only about raw codes or English text are not in this table; they are under "Raw codes and English text".

| Area | Issues |
|---|---|
| Money shown or booked wrongly | #1644 #1648 #1651 #1652 #1657 #1665 #1668 #1669 #1676 #1681 #1691 |
| Actions that fail or cannot be reached | #1642 #1643 #1662 #1663 #1664 #1667 #1677 #1680 #1690 |
| Privacy and attribution | #1654 #1665 #1673 (product decision) #1683 |
| Setup and residents | #1645 #1646 #1647 #1685 #1686 #1687 #1688 |
| Bank and collections | #1649 #1650 #1651 #1652 #1653 #1655 #1656 |
| Capital projects | #1657 #1658 #1659 #1671 |
| Flat labels | #1666 #1678 |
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

## Ambiguous requirements and decisions

The 28 open points were checked against master `5010196d` by reading the code (not re-run on screen). Decisions are proposals for the product owner.

| # | Question | Decision | Outcome |
|---|---|---|---|
| 1 | Manager home says Geciken 7, dues screen says 0 | Overdue means unpaid and past due, everywhere | #1726 |
| 2 | Chips and tiles count differently | Same rule; say which period is counted | #1726 |
| 3 | Charge created after its due date is not yet due | Keep: late fees count from an effective due date (#206) | No issue |
| 4 | Automatic closing date already past | Say it did not close and why | #1738 |
| 5 | New empty site reads "Güncel" | Show setup steps | #1741 |
| 6 | First fiscal year of a mid-year site | Short first year with explicit opening balances | #1739 |
| 7 | Owner advance unused on tenant debt; no "pay N months" | Keep: separate debtor ledgers; advance top-up exists | No issue |
| 8 | Contact consents default to allowed | Keep for debt and service notices; legal review advised for KVKK | No issue |
| 9 | Owner does not see the tenant | Show name and move-in date only | #1731 |
| 10 | No move-in date or invite step | Add the date; invite stays optional | #1730 |
| 11 | "Send message" ticked by default | Keep: it can be unticked before sending | No issue |
| 12 | Which month a reminder names | Keep: oldest overdue month and the total | Already behaves so |
| 13 | Reload signs the user out | Not a product defect: the test used the E2E build, which skips session restore | Withdrawn |
| 14 | Weak passwords accepted | Refuse repeated characters and simple sequences | #1728 |
| 15 | One-time password screen has no expiry | Print the expiry | Already in #1708 |
| 16 | Date pickers use the device date | Keep | No issue |
| 17 | Flat labels vary | `A Blok D:1` everywhere | #1743 |
| 18 | Banners and form errors persist | Not reproducible from code alone | Needs a screen retest |
| 19 | Generic failure messages | Specific cases were filed separately | Needs a screen retest |
| 20 | Land share fixed as x/1000; installments total 99% | Use the site's denominator; percentages already print with decimals | #1732 |
| 21 | Capital balance matched by title; early heating due date | Link by project id; refuse due date before period end | #1734, #1735 |
| 22 | No edit, cancel or dates for a capital project | Add them, with reversals after the first accrual | #1736 |
| 23 | Auditor sees read-only controls and empty heading | Render values as text | #1737 |
| 24 | Receipt detail lacks date, method, flat | The finance receipt viewer already has them | Not re-checked for the auditor |
| 25 | Accountant has no per-flat history | Open the statement read-only | #1742 |
| 26 | Hard-coded fallback IBAN | Never show an invented IBAN | #1727 |
| 27 | Test-user quick login on the login page | Not a product defect: shown only in test and developer builds | Withdrawn |
| 28 | Address shows ", İstanbul" | Join only the parts that exist | Already in #1707 |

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
- Passwords of invited test users were set directly in the test database so they could sign in.
- #1690 was reproduced once; after it, the backend was restarted to continue.

## Managing journeys better

See [JOURNEY_MANAGEMENT_SUGGESTION.md](JOURNEY_MANAGEMENT_SUGGESTION.md): journeys as versioned files in the repository, one result file per run, GitHub issues only for defects.
