# network-labs

Controlled lab examples, current/active lab source fixtures, client fixtures and repo-local scenario constructors (`lib/lab`).

## Contract

The authoritative requirements and ownership matrix are in the canonical FS:
`network-codex-agent/GAMP/FS/README.md`. This repository's FS coverage:
FS-030 FS-040 FS-150 FS-165 FS-590 FS-600 FS-620 FS-630 FS-640 FS-650 FS-660 FS-670 FS-680 FS-700 FS-705 FS-710 FS-720 FS-725 FS-730 FS-740 FS-750 FS-760 FS-770 FS-780 FS-790 FS-800 FS-810 FS-820

Every renderer/model layer consumes only its declared upstream contract (one
validated canonical realization bundle plus optional validated platform binding
for renderers); raw intent/inventory/CPM authority is never a renderer input.
Invalid, partial or ambiguous input fails visibly at the owning layer. Outputs
are deterministic and fail closed.

## API / usage

`labs`, `libBySystem.<system>.lab.scenario/.compile/.build`; shared test fixture helper in `tests/lib/model-fixture.sh`.

## Tests

```bash
./run-all-tests.sh
```

The suite is FS-driven and lives in `tests/`:
`tests/test_lab_contract.sh`.
