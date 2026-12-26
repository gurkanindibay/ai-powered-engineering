# G-APPR-05: exit advance refund or transfer

Build 744e6567, preset F9, 1280x800 and 375x812.

**Verdict: not testable beyond the request - blocked by open #1794.**

## Steps and results
- Setup through the API: tenant Oya Çelik (A Blok D:3) paid ₺2.522,50 cash, leaving ₺1.000,00 advance.
- Manager 1: "Tahliye" with "Ödeme iadesi talep et" ₺1.000,00. The amount is not prefilled with the balance. The default effective date came from the device clock and was refused with only "Tahliye işlemi kaydedilemedi." (#1791, open; partly a test-clock artefact). With 18.11.2026 the request was saved and pending.
- "Finans Masası > Talepler > Çıkış avans talepleri" is completely blank for manager 1 and manager 2, after "Yenile" and at phone width (#1794, open).
- Approve, reject, requester-cannot-approve and the money effect could not be exercised. No substitute was done through the API.

## Findings
#1794 and #1791 (both open, not fixed in this build). No new issue.

![Blank queue with one pending request](screens/G-APPR-05-1.jpg)
![Request sent for second approval](screens/G-APPR-05-2.jpg)
