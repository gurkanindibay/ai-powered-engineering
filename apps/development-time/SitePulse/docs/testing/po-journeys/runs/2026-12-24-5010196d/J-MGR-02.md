# J-MGR-02: invite residents and approve applications

**Execution 100/100 · Experience 68/100 · Quadrant: Works but painful**

24 December 2026 · build 5010196d · preset F4 · Turkish UI · 1280×800 and 375×812 · agentic product-owner retest (#1440).

## Goal

Invite residents with a link, share it, and approve applications from the queue.

## Steps taken

1. Signed in; scrolled to the bottom of home.
2. Davet Linki: read the link, tried Linki Kopyala and WhatsApp ile Paylaş.
3. Opened the link as an applicant (second browser, 375px) and submitted a tenant application, a duplicate, a flat 99 one and a second-owner one.
4. Closed the invite screen; the queue showed 2 without a reload.
5. Approved the tenant; copied the one-time password.
6. Rejected the second owner with a reason.
7. Signed in as the new tenant: forced password change.
8. Looked at the queue on a 375px phone.

Click count: about 8 for the manager's own path (invite, close, approve, done, reject with reason)

## Result

Goal completed unaided. All the earlier blockers are fixed. Approving a tenant still changes occupancy with only a vague warning.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Invite shared, one application approved, one rejected |
| Numbers match | 30 / 30 | Home figures: ₺8.800,00 open equals preset F4 |
| Ledger invariants | 15 / 15 | pm_ledger_health GREEN (5 passed, 0 failed) |
| Console and network | 15 / 15 | Only expected 409/400 refusals of bad applications, each with a message; dev/users 404 is a test artefact |

## Experience score

| Dimension | 1-5 | Reason (screen or tree evidence) |
|---|---|---|
| Findability (UX-06) | 3 | Invite button and queue at the bottom of home (j02-home: visible only after 800px scroll) |
| Efficiency (UX-07) | 4 | One or two taps per step |
| Form and error prevention (UX-05, UX-11) | 3 | Good refusals; approval has no confirmation or before/after (queue screen) |
| Money readability (UX-08) | 4 | No money in the flow beyond the home card |
| Feedback and states (UX-09) | 4 | Queue refreshes; clear approval and rejection messages |
| Copy and language (UX-10) | 4 | Plain Turkish; block written 'A' and 'A Blok' |
| Accessibility and layout (UX-01..04, 12) | 4 | Phone layout fits; link wraps readably |

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| Medium | fact | Tenant approval silently replaces the recorded occupancy | #1747 |
| Medium | fact | Reload signs the user out without explanation | #1748 |
| Low | judgment | Queue buried at the bottom of home, no history, mixed block labels | #1749 |

## Verified from earlier runs

- #1488 fixed (approval says nothing was sent)
- #1489/#1493 fixed (unknown flat and duplicate refused at submit)
- #1490/#1664 fixed (card explains why it cannot be approved, no approve button)
- #1491 fixed (link uses the app origin)
- #1492 fixed (queue updates without reload)
- Forced password change for the approved tenant works

## Suggestions

- Show pending applications at the top of home.
- Confirm approvals with before/after occupancy and a move-in date.
- Keep a processed-applications list.

## Ambiguities

- Should approving a tenant application on an owner-occupied flat be allowed at all, or go through a move-in flow? I treated it as allowed but needing confirmation.
- Is sign-out on reload intended?

## Not covered

- Real WhatsApp hand-off (wa.me is blocked here; the popup opened)
- Clipboard copy (headless browser has no clipboard permission; the fallback message appeared)

## Screens

![Queue with a blocked and an approvable application](screens/J-MGR-02-1.jpg)

![One-time password hand-over](screens/J-MGR-02-2.jpg)

![Queue on a phone](screens/J-MGR-02-3.jpg)
