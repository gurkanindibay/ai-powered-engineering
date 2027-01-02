# J-ACC-02: close a month

Build `24e07a58`, F5, accountant, Chromium desktop; board checked at 375×812.

The wizard displayed 10 passing checks and September totals of ₺10.100,00 accrued, ₺6.750,00 collected and ₺3.350,00 remaining. After confirmation it reported the month closed and offered its PDF pack. A snapshot row existed in the database; after reload the board showed one remaining month and October as closable. Five automated ledger checks passed; seven manual checks not run.

Follow-up: the site screen explained October automatic close was waiting for a three-day reminder period, and explicitly offered manual closure. Closed October through the same wizard; ₺9.950 − ₺6.750 = ₺3.200, two snapshot rows existed afterward, and five automated ledger checks passed. This exercises the waiting-period path and manual closure; other blocking causes were not tested.

Execution 85/100: goal 40, arithmetic 30, automated ledger 15, console/network not independently reviewed 0. Experience 75/100 (seven dimensions 4/5). No exposed enum or English error observed.
