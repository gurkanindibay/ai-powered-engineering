# J-MGR-02: invite residents and approve applications

**Execution 45/100 · Experience 43/100 · Quadrant: Rework**

22 December 2026 · commit `bf8735a5c2` · preset F4 (seeded clock 2026-11-19) · Turkish UI · desktop and emulated 375×812 phone. Stories 04-01 to 04-06. Agentic product-owner journey (#1440). Same content as [report.html](report.html).

## Findings

| Severity | UX rule | Finding | Screens | Issue |
|---|---|---|---|---|
| Blocker | UX-09, UX-10 | After approval the screen says the password and sign-in link were sent to the applicant by SMS and e-mail. Nothing was sent: the notifications table has 0 rows and the approval code calls no sender. A manager who trusts the message closes the screen and the applicant gets nothing. There is no copy button either. | S12 | #1488 |
| Blocker | UX-05 | Approving an application for block 'A', flat 7 created a second block 'A' with its own flat 7; the real flat is in 'A Blok'. Block Z flat 99 created a new block and flat. The new flats have no house type. The directory then hides the real A Blok 7, shows two 'A Blok' filters, and the flat counts disagree (home 7, directory 8, database 9). | S7, S16, S17, S19 | #1489 |
| High | UX-09 | Approving the tenant for occupied flat A-2 failed (HTTP 409) with no message at all; the card just stays. The server log says a tenant cannot move into a flat with no owner: 'A' 2 was treated as a new, empty flat. This tenant cannot be approved from the queue. | S14 | #1490 |
| High | UX-06 | The invite link is hard-coded to https://sitepulse.app/join/... and ignores SITEPULSE_PUBLIC_BASE_URL. It does not open this installation. I did not visit sitepulse.app, so whether it works in production is unverified. | S2, S18 | #1491 |
| High | UX-09 | The queue does not refresh by itself. Returning to the home screen still showed 0 applications with 4 pending; only a full page reload showed them. | S10 | #1492 |
| Medium | UX-05 | A duplicate application is accepted, and queue cards carry no warning for a duplicate, a flat that does not exist, or a flat already occupied. | S8, S13 | #1493 |
| Medium | UX-10 | Submission age is printed as a raw timestamp such as 2026-12-22T19:58:54.468098Z, wrapping over two lines on a phone. | S11 | #1495 |
| Low | UX-10 | The applicant sees the site slug instead of the site name and the raw invite token. The WhatsApp text has no site name or expiry. | S4 | #1495 |
| Low | UX-09 | No message after rejecting. An invalid link is reported only after the whole form is filled in. Copying closes the sheet, so sharing by WhatsApp afterwards means reopening it. | S3, S9, S20 | #1495 |


## What worked (fact)

- Invite link is created, copied and confirmed; WhatsApp opens wa.me with the link (checked by intercepting the page open).
- Applicant validation messages give an example of the correct format.
- Applicant gets an application number and a 'waiting for approval' status.
- Invalid link shows a helpful card.
- Rejection removes the card and stores the reason.
- The approved resident must change the temporary password, then lands on their home screen.

## Execution score: 45

| Signal | Points | Kind | Evidence |
|---|---|---|---|
| Goal completed | 10 / 40 | fact + judgment | Link had to be rewritten to the local host; one of three distinct applications could not be approved; two approvals produced wrong flats. |
| Numbers match the preset | 15 / 30 | fact | Money matches F4 (overdue ₺8.800,00; ₺1.500,00 of ₺9.750,00). Flat counts and occupancy do not. |
| Ledger invariants | 15 / 15 | fact | pm_ledger_health: GREEN, 5 passed, 0 failed, 7 need a GUI journey. Weak evidence: no charges were created by this journey. |
| Console and network | 5 / 15 | fact | No 5xx. Unexpected: 409 on approval (twice), 404 on bank-account and matching-criteria; also 401 on session refresh before sign-in. |


## Experience score: 43

Judgment. Mean of the seven ratings is 2.71 of 5, mapped to 0–100 as (mean − 1) / 4.

| Dimension | 1–5 | Reason | Screens |
|---|---|---|---|
| Findability (UX-06) | 4 | Invite button and queue are on the home screen, no wrong turns; on a phone they sit below the finance cards. | S1 |
| Efficiency (UX-07) | 4 | Invite and share in 2 taps, approve in 1. | S2 |
| Form and error prevention (UX-05, UX-11) | 1 | Good field validation, but flat and block are free text and approval creates whatever was typed, with no confirmation. | S7, S13, S16 |
| Money readability (UX-08) | 4 | Amounts are well formatted. Collected plus remaining does not equal the total, and the difference is not labelled. | S19 |
| Feedback and states (UX-09) | 1 | Silent failure, stale queue, false delivery message. | S10, S12, S14 |
| Copy and language (UX-10) | 2 | Raw timestamps, slug for site name, untrue delivery claim. | S4, S11, S12 |
| Accessibility and layout (UX-01 to UX-04) | 3 | Phone layout works; some labels and fields are cut off. Touch targets and semantics were not audited. | S5, S11, S18 |


## Limits of this run

- One walk by one judge, scored once; the plan's second scoring pass was not done.
- The applicant side used the same tab as the manager, with the link's host changed to localhost.
- Clipboard contents could not be read back. Submission times use the real clock, not the seeded one.
- Billing was not run, so the effect of new flats without a house type on charges is not verified.
- The temporary password in screen S12 is blanked.
- This is not scenario evidence and marks no scenario verified.

## Screens

### S1

Manager home: invite button and empty queue

<img src="screens/S1.jpg" width="800" alt="Manager home: invite button and empty queue">

### S2

Invite sheet (desktop): link points to sitepulse.app

<img src="screens/S2.jpg" width="800" alt="Invite sheet (desktop): link points to sitepulse.app">

### S3

Copy confirmed by a message; the sheet closes

<img src="screens/S3.jpg" width="800" alt="Copy confirmed by a message; the sheet closes">

### S4

Applicant form: site shown as a slug, token as an editable field

<img src="screens/S4.jpg" width="800" alt="Applicant form: site shown as a slug, token as an editable field">

### S5

Mobile: clear validation for bad e-mail and phone

<img src="screens/S5.jpg" width="300" alt="Mobile: clear validation for bad e-mail and phone">

### S6

Mobile: application #1 received (A, flat 7)

<img src="screens/S6.jpg" width="300" alt="Mobile: application #1 received (A, flat 7)">

### S7

Block Z flat 99 accepted, though neither exists

<img src="screens/S7.jpg" width="300" alt="Block Z flat 99 accepted, though neither exists">

### S8

Same person and flat accepted again as #4

<img src="screens/S8.jpg" width="300" alt="Same person and flat accepted again as #4">

### S9

Invalid link state (shown only after submitting)

<img src="screens/S9.jpg" width="300" alt="Invalid link state (shown only after submitting)">

### S10

Queue still shows 0 while four applications wait

<img src="screens/S10.jpg" width="300" alt="Queue still shows 0 while four applications wait">

### S11

Queue cards show raw machine timestamps

<img src="screens/S11.jpg" width="300" alt="Queue cards show raw machine timestamps">

### S12

Approval says the password was sent by SMS and e-mail

<img src="screens/S12.jpg" width="300" alt="Approval says the password was sent by SMS and e-mail">

### S13

Queue gives no warning for a missing flat, occupied flat or duplicate

<img src="screens/S13.jpg" width="800" alt="Queue gives no warning for a missing flat, occupied flat or duplicate">

### S14

0.7 s after a refused approval (HTTP 409): nothing on screen

<img src="screens/S14.jpg" width="800" alt="0.7 s after a refused approval (HTTP 409): nothing on screen">

### S15

Rejection with optional reason

<img src="screens/S15.jpg" width="800" alt="Rejection with optional reason">

### S20

After rejecting: card gone, no confirmation message

<img src="screens/S20.jpg" width="800" alt="After rejecting: card gone, no confirmation message">

### S16

Directory: new 'A 7' replaces 'A Blok 7'; two 'A Blok' filters

<img src="screens/S16.png" width="800" alt="Directory: new &#x27;A 7&#x27; replaces &#x27;A Blok 7&#x27;; two &#x27;A Blok&#x27; filters">

### S17

The new resident is told they live in 'A Blok D:7'

<img src="screens/S17.jpg" width="800" alt="The new resident is told they live in &#x27;A Blok D:7&#x27;">

### S19

After reload the home card says 7 flats (directory 8, database 9)

<img src="screens/S19.jpg" width="300" alt="After reload the home card says 7 flats (directory 8, database 9)">

### S18

Mobile invite sheet

<img src="screens/S18.jpg" width="300" alt="Mobile invite sheet">
