# J-MGR-05: reconciliation 

Build `24e07a58`, F9_RECON, Chromium, Turkish UI, desktop and mobile.

Uploaded the repository's synthetic Kuveyt Türk XLSX. The preview listed 18 transactions, including one match, 15 unmatched and two expenses. Assigned one unmatched ₺1.320,00 transaction to A-1; the confirmation preview showed ₺1.500,00 debt and the result showed ₺1.320,00 applied to debt and ₺0,00 to advance. Rejected another transaction with a reason; the rejected filter count became one. The mobile results screen was viewed.

A fresh run cleared the synthetic file: one manually assigned, 14 rejected as belonging to a different site, and one automatically matched owner payment approved. The matched confirmation explicitly predicted advance rather than closing the tenant debt, and the success message agreed. Two expense rows were outside the incoming-transfer queue. After reload and sign-in the unmatched queue was empty. Five automated ledger checks passed; seven manual checks were not run. No raw enum or English error was observed.

Execution 100/100: goal 40, observed preview/posting amounts 30, automated ledger checks 15, no unexpected application errors 15. Experience 75/100 (seven dimensions 4/5). Other banks, real bank feeds and additional debtor combinations were not tested.
