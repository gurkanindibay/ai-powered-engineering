# J-RES-09: first sign-in and Google

Build `24e07a58`, F8_CAPITAL, new approved resident, Chromium 375×812.

Approved an application, signed in with its temporary credential and was forced to choose a password. A short password received a Turkish validation error; a valid replacement reached home. After reload the old credential was refused and the new one worked. Google test sign-in opened the local test account chooser, but that account was not provisioned in the preset; the app gave a Turkish explanation and successful Google sign-in could not be tested. The previous typing/focus issue was not reproduced with the tested sequence. Five automated ledger checks passed; seven manual checks not run.

Execution 30/100: full goal blocked by unprovisioned Google persona 0, monetary comparison not performed 0, automated ledger 15, expected refusals only 15. This score includes test-data limitations and is not a finding that Google sign-in fails in production. Experience 68/100 (findability, efficiency, forms, money, feedback, language, layout: 4,4,4,4,3,4,3; fake Google chooser exceeds mobile width). No raw enum or English error observed. Real Google and account linking remain untested.

Usability observation filed as [#2326](https://github.com/gurkanindibay/ai-powered-engineering/issues/2326).
