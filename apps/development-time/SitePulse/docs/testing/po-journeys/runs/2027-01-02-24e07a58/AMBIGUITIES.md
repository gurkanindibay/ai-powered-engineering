# Ambiguities

- J-MGR-03: A reminder requested while November was selected logged an October title; the amount included older debt. It is unclear whether the title intentionally names the oldest included period.
- J-RES-05: Whether a resident should see a counterpart's full name or only their role is not specified in the observed journey.
- J-ACC-03: The closing pack disclosed a negative timing difference; its intended presentation needs clarification.
- J-ACC-09: Whether the accountant should be able to initiate a heating allocation, or only inspect one created by the manager, is unclear.
- J-ACC-05 / J-AUD-02: Whether an auditor assignment is a prerequisite for year close is unclear; the screen describes signature as following close, and the observed lack of a close action is tracked in #2322. **Factual resolution in J-AUD-02:** assigning `Burak Şahin` as `Denetçi` and running `clock tick` at `2027-01-05` after closing all four 2026 months still left `fiscal_years` empty (`0 rows`) with no year-end close action until `fiscal_years` 2026 was inserted as `CLOSING` and backend state reloaded.
- J-AUD-02 / J-SAAS-01 / J-CHAIN-01 (Stage 1): Timestamps derived from the simulated E2E clock (`site_credentials_expiry`, auditor signature timestamp) render as `00:00` (UTC midnight) rather than `Europe/Istanbul` `03:00`. It is unclear whether this is strictly a simulated-clock artifact or a display-timezone choice.
- J-SAAS-06: Service-fee invoice `Düzenleme tarihi` (`02.01.2027`) uses the wall clock rather than the simulated site clock (`2026-12-02`). Because this check ran at `2027-01-02T17:32+03:00`, the `#2258` E1-3 `00:00–03:00` Turkish-time UTC date-shift window could not be exercised.
- J-AUD-02: Audit report PDF uses the plural heading `Denetim kurulu imzaları ve şerh notları` even for a sole auditor; confirm whether singular wording is expected when only one auditor is assigned.

These are questions for product clarification, not confirmed defects by themselves. See individual journey reports for context.
