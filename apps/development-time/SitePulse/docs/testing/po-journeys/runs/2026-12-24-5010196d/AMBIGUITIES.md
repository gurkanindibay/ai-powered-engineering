# Ambiguous requirements: retest of 2026-12-24

Kept apart from defects. Each row in the first table needs a product decision; testing went on with the choice shown. None of these choices is a requirement until you confirm it.

## Decisions that change behaviour or money

| # | Question | Choice used in testing | Journeys |
| --- | --- | --- | --- |
| 1 | When an owner pays for a flat whose charge belongs to the tenant, does the money settle the tenant's debt or become the owner's advance? | Preview and posting must agree; which rule is right is open | J-MGR-05, J-MGR-08 |
| 2 | May a new tenant move in while the leaving tenant still has a debt or advance? | Money belongs to the person, never the flat | J-MGR-06 |
| 3 | Should an ownerless vacant flat be charged dues? | No, or only after a warning | J-MGR-01 |
| 4 | In a single-manager site, who is the second approver (reopen, seller-pays, payment plan, waiver)? | Auditor where one exists | J-ACC-04, J-MGR-07, J-MGR-09 |
| 5 | How does a site that joins mid-year close its first year? | Recorded as blocked | J-ACC-05 |
| 6 | Are bulk tariff correction and the heating split accountant or manager tasks? | Manager, as the app has it; scored as a gap for the accountant | J-ACC-07, J-ACC-09 |
| 7 | May a jointly liable owner see that the tenant paid, given the tenant privacy rule (#1463)? | Left open | J-RES-05 |
| 8 | May a tenant and owner see each other's name; may the auditor see raw bank statement text and sender IBAN? | Names visible; auditor should see the statement line | J-RES-04, J-RES-10, J-AUD-06 |
| 9 | Is "overdue" principal only, or principal plus late fees? The dashboard and portfolio differ by ₺617,50. | Assumed principal only on the dashboard | J-SAAS-03, J-SAAS-06, J-ACC-01 |
| 10 | Do late fees charged after 31.12 belong in that year's statement? | Left open | J-CHAIN-01 |
| 11 | May a year-end audit be signed with no month reviewed; may an auditor resolve their own finding? | Recorded, not filed | J-AUD-01, J-AUD-02 |
| 12 | May meeting votes and a decision be entered before the meeting date? | Filed as a low UX issue (#1818) | J-CHAIN-01 |
| 13 | Should a contractor payment need a password or second approval? | None required today; not filed | J-MGR-08 |
| 14 | Is a 10-character rule enough for passwords ("aaaaaaaaaaaa" is accepted)? | Treated as policy by this run | J-RES-09 |

## Added by the gap run

| Question | Choice used in testing | Path |
| --- | --- | --- |
| Is the automatic accrual and collections scheduler meant to be off in production (#1864)? | Filed as a bug to confirm | G-APPR-03 |
| May the recorder reject their own pending invoice? | Allowed | G-APPR-01 |
| May the auditor alone approve below the manager limit? | No (#1830) | G-APPR-01 |
| Who files waivers when an accountant is assigned? | The accountant | G-APPR-03 |
| Does an installment due after a sale date stay with the seller, as the statement says, or move to the buyer, as the code tries? | Not decided | G-APPR-06 |
| Are identical undated pasted bank lines a month apart duplicates? | Noted, not filed | G-BANK-03 |
| May an owner's capital contribution transfer settle operating dues? | Acceptable | G-BANK |
| What is the largest statement file that must be accepted? | 5.000 lines used as a large case | G-BANK-08 |

## All notes by journey

As each tester recorded them; the journey report has the context.

### [J-ACC-01](J-ACC-01.md)

- "4 daire borçlu" and "Toplam açık borç" include the current month (due 10.11). The preset's expected `amount_due` lists only the latest month per flat, so "overdue" can be read either way. Treated the database open total as correct.

### [J-ACC-02](J-ACC-02.md)

- "Clearing a blocked auto-close" has no accountant control; took it to mean being told why and closing manually.

### [J-ACC-03](J-ACC-03.md)

The 120 balance is negative (-1.500,00) because receipts for later months are booked to receivables before accrual. It may be the seeded data or a booking rule (340 would be expected for prepayments); needs an owner decision.

### [J-ACC-04](J-ACC-04.md)

Whether a single manager may decide an accountant's reopen request. The toast says yes, the manager screen says auditor or second manager.

### [J-ACC-05](J-ACC-05.md)

- How a site onboarded mid-year closes its first year.
- Recording the assembly decision is a manager task; the accountant only reads it.

### [J-ACC-06](J-ACC-06.md)

Follow-ups, reminders and plans are manager-only; assumed that is intended for the accountant.

### [J-ACC-07](J-ACC-07.md)

Whether the accountant may start the bulk tariff correction. The screen says the site manager does, while the journey is assigned to the accountant.

### [J-ACC-08](J-ACC-08.md)

Story 07-21 names only manager and resident; whether the accountant should get the flat timeline.

### [J-ACC-09](J-ACC-09.md)

Whether the accountant is meant to run the heating split (journey says yes, the app gives it to the manager).

### [J-ACC-10](J-ACC-10.md)

Whether "the contacts I need" includes phone or e-mail. Treated privacy by default as intended.

### [J-AUD-01](J-AUD-01.md)

- May the auditor who raised a finding also mark it resolved, or should the manager answer first?
- A page reload signs the user out on this stack (cross-port API); treated as a test-environment
  artefact, not verified on a same-origin deployment.

### [J-AUD-02](J-AUD-02.md)

- Should a signature with no monthly review done be allowed? All 12 months were unreviewed and
  signing was offered without any warning.

### [J-AUD-03](J-AUD-03.md)

- "Yetkilerim" says "Defter kayıtlarını değiştiremezsiniz" while the auditor may approve expense
  invoices and reopen requests; whether these count as changing the books is not stated.

### [J-AUD-04](J-AUD-04.md)

- Whether the pack should be re-generated when a finding is raised after the close (it is frozen at
  v1, yet prints findings).

### [J-AUD-05](J-AUD-05.md)

- Should the auditor see an unlinked decision as year-end approval? Treated as not linked.

### [J-AUD-06](J-AUD-06.md)

- Should the auditor see the raw bank statement text and sender IBAN (personal data), or only a
  masked form? This report assumes they should see the statement line.

### [J-CHAIN-01](J-CHAIN-01.md)

- "Shared unit": taken as owner and tenant jointly liable (KMK 22); there is no co-ownership screen.
- "Approve residents": manager-added residents need no approval step.
- Whether an empty land share on an existing flat should apply the usual share.
- Whether late fees charged after 31.12 belong in that year's statement.
- Whether meeting records may be entered before the meeting time.

### [J-MGR-01](J-MGR-01.md)

- Should an ownerless flat be charged at all? I judged no (or only after a warning).
- Should import require e-mail and phone? The person form requires neither.

### [J-MGR-02](J-MGR-02.md)

- Should approving a tenant application on an owner-occupied flat be allowed at all, or go through a move-in flow? I treated it as allowed but needing confirmation.
- Is sign-out on reload intended?

### [J-MGR-03](J-MGR-03.md)

- Should 'Son hatırlatma' follow the simulated clock? It shows the real date (test-environment clock), treated as an artefact.

### [J-MGR-04](J-MGR-04.md)

- The date field defaults to the browser date (2026-12-24) while the server clock is 2026-11-19, and the receipt shows 19.11.2026. I treated this as a simulated-clock artefact.

### [J-MGR-05](J-MGR-05.md)

- When an owner pays for a flat whose charge belongs to the tenant, should it settle the tenant's debt? I judged that the preview and the posting must agree either way.

### [J-MGR-06](J-MGR-06.md)

- May a new tenant move in while the previous tenant still has credit or debt? I treated money as belonging to the person, not the flat.

### [J-MGR-07](J-MGR-07.md)

- Who is the second approver in a single-manager site? Not discoverable in the UI.

### [J-MGR-08](J-MGR-08.md)

- Should a contractor payment need a second approver or password? None is asked.
- Percent labels (33,34) beside equal ₺35.000,00 amounts on the seeded project may be seed data.

### [J-MGR-09](J-MGR-09.md)

- E-mail and letter reminders are marked 'Gönderildi' although nothing external was sent in this environment; delivery status semantics are unclear.

### [J-MGR-10](J-MGR-10.md)

- Should announcements also send a notification or be targeted to owners/tenants?

### [J-MGR-11](J-MGR-11.md)

- Should a wrong-flat correction keep the original payment date? The new receipt takes today's server date.

### [J-MGR-12](J-MGR-12.md)

- Ownerless vacant flat shows 'Sorumlu: Boş Daire'; a clearer 'Malik kayıtlı değil' may be intended.

### [J-RES-01](J-RES-01.md)

- The charter persona (Ayşe) owes nothing in preset F5, so the payment half was run as the tenant Selin.
- The seed manifest reports 1522.50 for A-2 while the ledger holds 3122.50 (two open months); the screen was compared with the ledger.

### [J-RES-02](J-RES-02.md)

- Whether 'Toplam Hesap Bakiyesi' is meant to be per flat or per person; treated as per person because of the word 'Toplam'.
- Tab visibility was simulated in headless Chromium to verify the resume reload.

### [J-RES-03](J-RES-03.md)

- The month accrual was done through the manager API as setup, not through the manager screens.

### [J-RES-04](J-RES-04.md)

- Whether a tenant may see and tick the owner's name in payment matching preferences.
- The capital guidance says the tenant may deduct a payment from rent although the tenant has no pay action.

### [J-RES-05](J-RES-05.md)

- Whether the owner may see that the tenant paid; the privacy rule (#1463) hides tenant data, the charter asks for 'who paid what'. Treated as a product decision.

### [J-RES-06](J-RES-06.md)

- The household invite creates an account without manager approval; the charter expects a waiting step. Treated as intended for household members.
- Whether a rejected applicant must be told in the app; no channel exists and e-mail/SMS is off in this environment.

### [J-RES-07](J-RES-07.md)

- Seeded receipts have no allocation lines and issuer 'Site Yönetimi' in their PDF; app-generated receipts are complete, so this was treated as seed data.

### [J-RES-08](J-RES-08.md)

- English project name and description come from the seed data and were not treated as a defect.

### [J-RES-09](J-RES-09.md)

- Password policy is only 10 characters; 'aaaaaaaaaaaa' is accepted. Treated as product policy.
- Google sign-in and account linking are untestable locally.

### [J-RES-10](J-RES-10.md)

- Whether a tenant may see the owner's name.

### [J-SAAS-01](J-SAAS-01.md)

- Should a site name be unique? Assumed: allowed but warned.
- Should blocks be mandatory? Assumed: optional, never invented.

### [J-SAAS-02](J-SAAS-02.md)

- Expiry shows as "04.09.2026 00:00", about three days after issue. Whether the policy is whole days or 72 hours is not stated; assumed whole days.

### [J-SAAS-03](J-SAAS-03.md)

- "Gecikmiş" is principal only while the seed's overdue figure counts the current period with late fee. Assumed the footnote defines the intended scope.

### [J-SAAS-04](J-SAAS-04.md)

- Deletion says it cannot be undone while the row is soft-deleted. Assumed intended for the user.

### [J-SAAS-05](J-SAAS-05.md)

- The admin can read the platform audit trail including manager and person events. Assumed permitted.

### [J-SAAS-06](J-SAAS-06.md)

- Invoice period can be the current month before it ends. Assumed allowed.
- The portfolio "açık alacak" includes late fees while the dashboard "Gecikmiş" is principal only. Assumed intended, but the two screens differ by ₺617,50.
