# J-MGR-02: invite and approve

Build `24e07a58`, F4, Chromium, Turkish UI, 1280×800 manager and 375×812 applicant and resident directory.

## Result

The manager opened the invitation; an applicant used its link, submitted an application, and saw a Turkish pending state. The manager approved a tenant for A-1, after a before/after confirmation showed the existing owner, incoming tenant, and move-in date. The success screen generated credentials and explicitly said they were not sent. The resident directory updated. Home remaining debt was ₺8.800,00, matching F4. An application for ownerless A-7 was refused at approval with a Turkish explanation.

Execution: 100/100: goal 40, expected amount 30, five automated ledger checks green 15 (seven manual checks not performed), and no unexpected application errors 15. The ownerless approval 409 was an expected refusal. Experience: 75/100 (seven dimensions each 4/5).

## Findings and limitations

No confirmed product defect, exposed enum or English error was observed in this path. The prior concern about an unexplained occupancy change was addressed by the shown confirmation in this case; other occupancy combinations were not retested. Clipboard contents and real WhatsApp delivery were not verified. Approval was exercised for one tenant only; rejection and newly provisioned login were not tested. The manager queue showed the second application after navigating away and back.

## Ambiguities

None encountered for the exercised path.
