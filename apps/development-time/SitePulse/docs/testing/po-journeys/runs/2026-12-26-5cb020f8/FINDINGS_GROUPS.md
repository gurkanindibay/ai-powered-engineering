# Findings grouped for fixing: run 2026-12-26-5cb020f8

102 findings recorded, 94 after merging duplicates. Filed as 39 issues; tracker #2007.

| Order | Group | Critical | High | Medium | Low | Mostly touches |
| --- | --- | --- | --- | --- | --- | --- |
| A | Bank import books money wrongly or blocks it | 2 | 3 | 2 | 1 | reconciliation matching and import screens |
| B | Approvals nobody can complete on a small team | 1 | 3 | 0 | 0 | four-eyes / self-approval rules |
| C | Screens offered to a role the server then refuses (or over-shares) | 1 | 3 | 2 | 2 | authorization guards and role-gated buttons |
| D | Ownership and tenant changes | 0 | 3 | 4 | 1 | occupancy, title transfer, reassignment forms |
| E | Collecting debt: wrong amount, wrong debt or wrong person | 0 | 2 | 4 | 3 | dues screen, unit panel, collection forms |
| F | Ledger, period close and year-end correctness | 0 | 1 | 5 | 7 | accounting services and year-end screens |
| G | New-site setup and onboarding | 0 | 1 | 4 | 2 | setup checklist, house types, blocks, import |
| H | What a resident sees and pays | 0 | 0 | 3 | 8 | resident home, statement, card payment |
| I | Raw ids, e-mails, English text and mixed dates | 0 | 0 | 2 | 12 | shared name, date and label formatting |
| J | Missing or stale feedback and small screen defects | 0 | 0 | 0 | 10 | forms, toasts, navigation |
| K | Test tooling, not the product | 0 | 0 | 0 | 2 | scenario seeder and ledger health check |
| | **Total** | 4 | 16 | 26 | 48 | |

## A. Bank import books money wrongly or blocks it

| Finding | Severity | What is wrong | Earlier issue / note |
| --- | --- | --- | --- |
| T5-15 (#1968) | Critical | 'Daireyi Değiştir' is ignored by the server: a bank transfer the manager reassigned to D:5 is booked to D:4 |  |
| T1-11 = T5-16 (#1969) | Critical | After approving a flat's payment, a later transfer for the same flat is refused as 'already uploaded/paid' and cannot be recorded |  |
| T5-01 (#1970) | High | Bank import shows name-only matches as matched flats ('Belirlenemedi', ₺0 debt, all to advance), preselects them, then approval fails 422 with a raw English error | related to closed #1774 (preview promises differ from allocation), possible regression |
| T5-11 (#1971) | High | Bank approval toast says 'aidat transferi onaylandı ve borç kapatıldı' although ₺18,76 stays open (partial payment) |  |
| T1-12 (#1972) | High | Full-screen reconciliation and the approval confirmation show the tenant and hide that an owner's transfer goes to advance | 1774 (closed; fixed only in the preview) |
| T5-17 (#1973) | Medium | Transfer line with the unit's virtual IBAN is matched by name to the owner's other flat | #1519 related |
| T1-13 (#1973) | Medium | 'kiracı borcuna işle' in the import preview only toggles the row's checkbox when the accessibility tree is on |  |
| T1-14 (#1973) | Low | Manual bank assignment shows the flat as '1 Blok D:3' and lists only one person per flat, hiding the owner the payer hint points to | 1778 (closed; label wrong again) |

## B. Approvals nobody can complete on a small team

| Finding | Severity | What is wrong | Earlier issue / note |
| --- | --- | --- | --- |
| T1-18 (#1974) | Critical | Sole manager cannot approve their own expense: no 'Onayla', the manager's person record is counted as a second manager | 1886 (closed; regression or never effective with a database) |
| T1-15 (#1975) | High | On a single-manager site the exit-advance refund can be requested but never approved |  |
| T2-13 (#1976) | High | Payment reassignment request is always refused without a password prompt | follow-up of #1860 (closed) |
| T2-14 (#1977) | High | On a one-manager site with an accountant a payment reassignment can never be approved; the app still offers 'Onayla' and then fails with a generic error | related closed #1859, #1860, #1886 |

## C. Screens offered to a role the server then refuses (or over-shares)

| Finding | Severity | What is wrong | Earlier issue / note |
| --- | --- | --- | --- |
| T4-06 (#1978) | Critical | regression: accountant still cannot pick a debt for an accrual correction - choosing a flat answers 404 'İstenen kayıt veya kaynak bulunamadı' | #1780 (closed) - regression |
| T3-07 = T5-10 (#1979) | High | regression #1767: tenant gets 404 on the receipt the owner paid for the tenant's joint debt | 1767 |
| T5-04 (#1980) | High | Auditor's 'Makbuz PDF indir' on a receipt always fails: 404 'İstenen kayıt veya kaynak bulunamadı' | same symptom as closed #1767 (tenant), now for the auditor |
| T5-05 (#1981) | High | Receipt link inside the journal entry opens 'Veri alınamadı' for the auditor (404) | regression of closed #1754 (was 403, now 404) |
| T4-07 (#1982) | Medium | 'Toplu Tarife Düzeltmesi' is offered to the accountant and opens 'Erişim Engellendi' with a useless retry |  |
| T5-19 (#1982) | Medium | Manager is offered the whole year-close wizard and is refused only at the last step because an accountant is assigned |  |
| T3-12 (#1982) | Low | After Google sign-in the tenant home requests the owner-only household list and gets 403 |  |
| T3-13 (#1982) | Low | Tenant's matching-criteria response returns the owner's name as resident_name and in registered_payer_names | 1759 |

## D. Ownership and tenant changes

| Finding | Severity | What is wrong | Earlier issue / note |
| --- | --- | --- | --- |
| T2-01 (#1983) | High | Title transfer says existing debt stays with the seller, then files requests to move the already-accrued capital installment (₺5.000,00) to the buyer | related closed #1857, #1799 |
| T1-07 (#1984) | High | Approving a tenant application on an owner-occupied flat always fails (409), although the confirmation screen promises it | 1747 (closed; fix broke the approval: regression) |
| T2-15 (#1985) | High | Reassignment form defaults the target payer to the owner although the source payment and the target flat's debt are the tenant's | related closed #1800 |
| T2-09 (#1986) | Medium | Capital audit CSV puts a sold flat's whole accrued share on the new owner although the debt is still the seller's |  |
| T2-02 (#1986) | Medium | Transfer success message claims the move date falls in a closed month when no month is closed |  |
| T1-08 (#1986) | Medium | Re-submitting a pending application says an account already exists and to sign in |  |
| T2-20 = T5-13 (#1986) | Medium | 'Uygulama daveti oluştur' after a tenant move-in shows 'Davet bağlantısı oluşturulamadı' over a dialog that holds the link | related closed #1791 |
| T2-21 (#1986) | Low | Title-transfer and collection date fields default to the device date while move-in uses the server's site date |  |

## E. Collecting debt: wrong amount, wrong debt or wrong person

| Finding | Severity | What is wrong | Earlier issue / note |
| --- | --- | --- | --- |
| T2-06 (#1987) | High | 'Tahsil Et' on a capital owner row pre-fills the whole project share, so most of the money goes to operating advance, not the project |  |
| T1-09 (#1988) | High | Bulk reminder confirmation is blank: title and recipient list are hidden, only Vazgeç and Tümüne Gönder show | 1756 (closed; its fix caused this; also regression of #1504) |
| T2-18 (#1989) | Medium | 'Tahsilat Gir' on a flat pays only the current month and prefills its remainder although older months are open | related closed #1805, #1761 |
| T1-16 (#1989) | Medium | Unit panel hides 'Tahsilat Gir' and 'Hatırlat' for an indebted flat depending on the month selected on the dues screen |  |
| T2-22 (#1989) | Medium | Dues list shows the new owner's name (with 'Hatırlat') next to the seller's overdue debt | related closed #1654 |
| T2-07 (#1989) | Medium | Accruing an installment silently applies owners' advances to older capital debt; neither confirmation nor toast says so |  |
| T1-10 (#1989) | Low | Row 'Tahsilat Gir' on a flat with older debt opens a single-month form that cannot take the total shown |  |
| T4-11 (#1990) | Low | Overdue flats list looks unsorted after a not-yet-due charge: it is ordered by an amount the row does not show |  |
| T5-14 (#1990) | Low | 'Toplu Aidat Tahakkuku' is permanently disabled once the only billed month is complete; no way to bill the next month by hand and no hint that the scheduler will |  |

## F. Ledger, period close and year-end correctness

| Finding | Severity | What is wrong | Earlier issue / note |
| --- | --- | --- | --- |
| T4-15 (#1991) | High | An opening credit leaves the advance ledger inconsistent once it is offset (integrity view flags advance_balance_vs_ledger) | opening balances feature #1739 |
| T4-13 (#1992) | Medium | December dues with a January due date are missing from the closed year's income, flat statements and year-end pack |  |
| T5-20 (#1992) | Medium | Year statement omits the advance held at year end: payments shown (₺2.521,84) do not equal what the resident paid (₺3.857,79) | #1812/#1813 follow-up |
| T4-04 = T5-18 (#1992) | Medium | Year-end audit report and pack warn about missing auditor review for pre-system quarters (2026-03, 2026-06) and show them as ISO months |  |
| T5-07 (#1992) | Medium | After signing, the year-end audit report and its PDF drop the warnings (missing monthly reviews, accepted reasons) shown when signing |  |
| T4-12 (#1992) | Medium | Opening balance correction refuses an invalid reserve with only 'Girilen bilgiler geçersiz veya eksik.' | feature from #1962/#1964 |
| T4-14 (#1993) | Low | Opening balance correction confirm shows no old/new values, and the history shows no author |  |
| T4-01 (#1993) | Low | 'Otomatik kapanış tamamlanmadı' card names no month or date, gives no next step and stays after the accountant closes the month | follow-up of #1718 |
| T5-21 (#1993) | Low | Month-close blocker 'Banka hareketleri eşleştirilmeli' names no transfer and no one to act, and is not clickable |  |
| T5-08 (#1993) | Low | Signing screen preselects 'Onay' under a label 'Oy' and repeats the same review warning five times with '[Uyarı]' tags |  |
| T5-09 (#1993) | Low | Decisions book does not say which fiscal year a decision approves; flat statements list no owner or tenant name |  |
| T5-03 (#1994) | Low | Auditor badge '2 dönem işlem bekliyor' while three closed months await review |  |
| T3-16 (#1994) | Low | Yearly statement is only at the bottom of Hesap Ekstresi and says 'Taslak' without explaining it | 1787 |

## G. New-site setup and onboarding

| Finding | Severity | What is wrong | Earlier issue / note |
| --- | --- | --- | --- |
| T1-01 (#1995) | High | Adding a house type with an existing name silently replaces its tariff |  |
| T6-01 (#1996) | Medium | City entered for a new site is discarded: not shown on the card and search by city finds nothing |  |
| T1-02 (#1996) | Medium | After the Excel import the accrual form and home still use the old unit list |  |
| T1-03 (#1996) | Medium | Accrual preview estimate includes ownerless flats that will not be charged |  |
| T1-05 (#1996) | Medium | Setup step 'Blok ve daireleri ekleyin' opens the residents list, not the block form |  |
| T1-04 (#1996) | Low | Bulk block form ignores the floor count when numbering floors |  |
| T1-06 = T6-03 (#1997) | Low | Day-one polish: second setup card contradicts the checklist; 'Kişilere dön' goes home; floor/unused sample row |  |

## H. What a resident sees and pays

| Finding | Severity | What is wrong | Earlier issue / note |
| --- | --- | --- | --- |
| T3-15 (#1998) | Medium | Jointly liable owner is told 'Borcunuz yok' and totals leave out the joint debt shown beside them | 1768 |
| T3-04 (#1998) | Medium | Paying a chosen debt from the statement gives no waiting state: selection just resets and the debt stays listed |  |
| T3-11 (#1998) | Medium | Google sign-in with an account no one is registered with only says 'Girilen bilgiler geçersiz veya eksik' |  |
| T5-22 (#1998) | Low | Statement does not refresh after the card checkout completes |  |
| T3-05 (#1998) | Low | Owner with two flats lands on the debt-free one, so the headline figure reads ₺0,00 |  |
| T3-08 (#1999) | Low | Capital project shows 'Dairenizin Kalan Borcu ₺0,00' although two installments of ₺5.000,00 are still to come | 1784 |
| T3-06 (#1999) | Low | Tenant's capital card invites paying and deducting from rent but offers no amount and no way to pay |  |
| T3-03 (#1999) | Low | 'İtiraz et' sits left of each payable debt and is more prominent than the pay checkbox |  |
| T3-02 (#1999) | Low | Home offers two near-identical entries 'Hesap Özeti' and 'Hesap Ekstresi' that open different screens |  |
| T4-10 (#1999) | Low | Accountant directory and statement speak as if to the resident and put a tenant's debt on the owner's row |  |
| T3-10 (#2000) | Low | Profile 'Şifre Değiştir': error banner repeats 'Şifre güncellenemedi' and the reason appears only in a transient toast |  |

## I. Raw ids, e-mails, English text and mixed dates

| Finding | Severity | What is wrong | Earlier issue / note |
| --- | --- | --- | --- |
| T2-03 (#2001) | Medium | Correction approval cards show internal ids ('Kişi #11', 'Kişi #4') and English system reasons | regression of #1859 (closed, internal ids on correction approval cards) |
| T6-05 (#2001) | Medium | Audit event detail shows database column names and raw values |  |
| T2-11 (#2001) | Low | Follow-up file and payment plan cards name no person, and plan details print 'user:10 <e-mail>' | related closed #1803, #1779 |
| T2-16 (#2001) | Low | Reassignment queue shows the requester as a bare user number | same family as #1859, T2-11 |
| T4-03 (#2001) | Low | Reopen decision and approval show the decider as an e-mail address instead of a name | same family as #1622/#1624 |
| T5-06 (#2002) | Low | Audit log says 'oy verildi' for the sole auditor's own actions and 'Erişim reddedildi' without saying what was refused |  |
| T1-17 (#2002) | Low | Tenant-change and finance screens show internal or second-person text: 'user:2 <email>', 'Borcunuz yok' about other people, ISO dates |  |
| T2-17 (#2002) | Low | Cash desk and receipts use mixed date formats (10.9.2026, 2026-11-19) |  |
| T3-09 (#2002) | Low | Dates shown in three formats: ISO 'Taşınma Tarihi 2026-11-19' on approval, '2.1.2027' on the invite link, dd.MM.yyyy elsewhere |  |
| T5-12 (#2002) | Low | Cash receipt and cash form show ISO dates (2026-11-25) |  |
| T4-02 = T5-02 (#2003) | Low | Closed month shows two different times for the same closing (19.11.2026 03:00 and 19.11.2026 00:00) |  |
| T3-01 (#2003) | Low | Resident screens print the period bookkeeping state 'AÇIK' next to months, also on fully paid ones |  |
| T2-19 (#2003) | Low | People directory warns 'Daire / rol yok' on the accountant, who has the Muhasebeci role |  |
| T4-08 (#2003) | Low | Accountant flat history polish: journal amounts show no debit/credit direction, the flat filter lists flats unsorted, late fee splits into unexplained rows, and the statement receipt has no PDF |  |

## J. Missing or stale feedback and small screen defects

| Finding | Severity | What is wrong | Earlier issue / note |
| --- | --- | --- | --- |
| T2-04 = T6-06 (#2004) | Low | Old validation error toast stays on the password step-up screen after the field is fixed |  |
| T2-05 = T6-08 (#2004) | Low | Console 'Null check operator used on a null value' right after a title transfer saved through step-up |  |
| T2-08 (#2004) | Low | After accruing an installment the capital tab jumps back to the first project |  |
| T2-10 (#2004) | Low | Logout fires signed-out data requests (401), including GET /api/v1/residents//tenant with an empty id |  |
| T2-12 (#2004) | Low | Publishing an announcement gives no confirmation (editing one does) | partial regression of #1646 / #1875 |
| T6-02 (#2005) | Low | 'Formu Temizle' on the login screen immediately shows required-field errors on the cleared fields |  |
| T6-04 (#2005) | Low | Audit filter buttons stack one per row, pushing the events down | 1750 |
| T6-07 (#2005) | Low | Service invoice preview omits the period and grand total | 1763 |
| T6-09 (#2005) | Low | Kuveyt Türk screen shows no connection status; testing an unconfigured connection gives only a generic error |  |
| T4-09 (#2005) | Low | Heating split warns about an ownerless flat only at the final posting step and calls preview (409) on a period with no readings | follow-up of #1795 |

## K. Test tooling, not the product

| Finding | Severity | What is wrong | Earlier issue / note |
| --- | --- | --- | --- |
| T4-05 (#2006) | Low | Test tooling: preset receipts have an empty allocation_breakdown, so year-end statements count seeded payments twice |  |
| T4-16 (#2006) | Low | (test tooling) Ledger health I11 reports every opening debt as due before it was created |  |

## Why earlier fixes did not hold

Paths are relative to `apps/development-time/SitePulse/`, read at 5cb020f8.
This section is a snapshot of that build: later commits on `master` may already fix some findings, so check the issue
and the code before starting.

### Confirmed in the code

| Finding | Earlier issue / PR | Why it still fails |
| --- | --- | --- |
| T1-18 sole manager cannot approve own expense | #1886 / #1941 | The database load adds each person card as a `person-<id>` user with role `SITE_MANAGER` (`backend/src/db/sync_loaders_core.rs`). `active_site_managers` (`services/finance_common.rs`) then counts two managers when no management term is recorded. The tests use in-memory fixtures without person cards. |
| T4-06 accountant gets 404 picking a debt | #1780 / #1879 | Middleware (`backend/src/auth.rs`, any `unit_id` query) calls `authorization::unit`, which admits no accountant. The test calls the handler directly and skips the middleware. |
| T3-07 tenant cannot open the receipt | #1767 / #1879 | The fix only widened read access by `on_behalf_of_person_id`. `card_payment_panel.dart` never sends `paysTenantLiability`, so that column stays empty on this card path. |
| T5-04, T5-05 auditor gets 404 on receipts | #1754 / #1880 | The "receipt" resource guard (`backend/src/authorization.rs`) calls `unit()` first and allows no auditor. The fix added a permission check but did not change the guard. |
| T1-09 bulk reminder confirmation is blank | #1756 / #1951, also #1504 | `AppFullscreenPage.buildBottomBar` wraps the bar in `Align` without `heightFactor` when `maxWidth` is set, so the bar fills the screen. |
| T2-01 already-accrued debt moves to the buyer | #1857, #1799 / #1866, #1921 | `sale_clearance_service.rs` picks capital dues by `due_date > transfer_date`, which includes accrued installments. |
| T2-13 reassignment refused without password prompt | #1860 (follow-up) | `payment_reassignment_page.dart` `_submit` has no step-up retry; only the approval queue has it. |
| T2-12 no confirmation after publishing an announcement | #1875 / #1922 | Only the edit path got a message; `_submit` in `announcement_composer_page.dart` just closes the page. |
| T1-07 approving a tenant application fails (409) | #1747 / #1899 | Approval applies `TenantMoveIn`, which the domain allows only on an owned, vacant flat (`unit_state.rs`). |

### Found in passing while confirming (new causes, no earlier fix)

| Finding | Cause |
| --- | --- |
| T5-15 reassigned bank line is ignored | `handlers/reconciliation/match_actions.rs` keeps the matched flat whenever one exists and drops the manager's choice. |
| T1-11 new transfer rejected as duplicate | `reconciliation_controller.dart` treats a paid flat as "this transaction was already uploaded". |
| T2-15 payer defaults to owner | `payment_reassignment_page.dart` starts with `_role = 'OWNER'`. |

### Not yet confirmed in the code

T1-12 (#1774 / #1907, tester saw the fix only in the preview), T1-14 (#1778 / #1936), T2-03 (#1859 / #1892), T2-18 (#1805 / #1923), T2-20 (#1791 / #1899), T3-08 (#1784 / #1918), T3-13 (#1759 / #1914), T3-15 (#1768 / #1919), T4-01 (#1718 / #1880), T4-09 (#1795 / #1809), T6-04 (#1750 / #1898), T6-07 (#1763 / #1907). Each will be traced before its issue is written.

### Common patterns for the fixing agents

- **Test bypasses the real path:** call the route through the middleware, and load from the database, not from fixtures.
- **One of several paths fixed:** search every caller (two card screens, two receipt URLs, create and edit).
- **Verify on the screen:** several fixes passed backend tests while the screen still fails.
