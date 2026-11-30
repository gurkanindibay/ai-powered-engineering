# Engineering harness acceptance catalogue

`catalog.json` defines the public epic and story labels. Each story points to one Gherkin feature whose stable `@HSC-xx-yy-nn` tags identify its scenarios. `evidence.json` maps each scenario to one or more required evidence records using the evidence lane, exact suite, and case ID. A `supporting` record is informative and does not count as required evidence. H-08 has required adapter evidence for the validated dispatch pipeline; its two live qualification scenarios remain `planned` until an operator-owned pilot supplies evidence.

## Add or repair a scenario mapping

1. Add the epic/story relationship to `catalog.json` and create or update the story's feature file.
2. Give each scenario a unique ID in the `HSC-xx-yy-nn` form.
3. Add one or more entries to `evidence.json`. Use the full unittest module, class, and method ID, or the exact fixture ID from `config/engineering-harness/coordinator-scenarios.json`. The suite is the workflow's suite directory (or `coordinator-simulation` for simulation fixtures).
4. Run `python3 scripts/validate_harness_catalogue.py --json`. It checks IDs, feature presence, lanes, suite ownership, current unittest methods, and fixture IDs. CI runs the same validator before the existing suite entry points.

Gherkin documents acceptance; it does not add a second test runner. Existing unittest and simulation commands remain the source of executable results.
