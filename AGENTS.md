# AGENTS.md: network-labs

Read the executable functional contract before changing behavior:
`../network-codex-agent/GAMP/FS/README.md` (and `GAMP/FS/README.md` for the site
repo). The FS is the single requirements/design contract; cite stable `FS-NNN`
IDs and the owning-layer fact only. There is no legacy multi-layer spec bible, trace-chain filename/header, or generated status table; do not reintroduce one.

## How to work here

- Root cause first: find the first wrong owning layer, write a focused failing
  test in that layer, record RED, then make the smallest fix and record GREEN.
- This repository owns: Controlled lab examples, current/active lab source fixtures, client fixtures and repo-local scenario constructors (`lib/lab`).
- FS coverage for this repository: FS-030 FS-040 FS-150 FS-165 FS-590 FS-600 FS-620 FS-630 FS-640 FS-650 FS-660 FS-670 FS-680 FS-700 FS-705 FS-710 FS-720 FS-725 FS-730 FS-740 FS-750 FS-760 FS-770 FS-780 FS-790 FS-800 FS-810 FS-820
- Tests are lean, reusable scenario/property tests under `tests/` (run with
  `./run-all-tests.sh`; individual scripts also run directly). Tests cite FS IDs;
  no copied per-atom tests, no existence-only stubs, no skipped verdicts.
- Use the shared model fixture helper `../network-labs/tests/lib/model-fixture.sh`
  when a test needs a real canonical bundle; never commit generated outputs or
  local path flake inputs.
- Never edit or read protected production surfaces (`prod-network/prod/`,
  `prod-network/current/`, `*-prod` / `*-legacy-prod` configs/secrets/pins, or
  `secrets/` values). Never add SSH keys or grant agent-box access. SAT is
  operator-only: never run or schedule SAT and never SSH to s-nodus or `-new`
  hosts; work only in tests and the emulated HAT environment.
- No `lib.mkForce` in `-new` fixtures; no `TODO`/`BUG` markdown. Delete dead or
  legacy paths instead of layering compatibility shims.
- Commit on canonical `main` from the existing `~/github/network-labs` checkout, push
  normally (never force), and keep dependency flake locks on branch-based
  `network-*` inputs that follow root `nixpkgs`.

## Shared network-* code reuse / Ponytail rules

- Shared home for non-layer-owned test/plumbing helpers is `nixos/library/network/`
  (sibling of the network-* checkouts): `run-all-tests.sh` (canonical runner) and
  `pre-commit-nix-parse.sh` (canonical `.githooks/pre-commit`). Delegate to the
  shared copy; do not carry a byte-identical per-repo copy (FS-981).
  `controlled-skip.nix` is an implementation-layer contract owned by
  `network-compiler`; downstream layers import it through the flake input chain.
- Ponytail discipline: the smallest complete change. Delete duplicate code and
  stale copies, never add a second implementation or back-compat shim
  (FS-981, FS-984). Network semantics (routes, routing style, loopbacks,
  NAT/NAT66, DNS policy, firewall allows, prefixes) stay in their owning layer;
  test/fixture plumbing is the only thing that moves to the shared home
  (FS-985, FS-987).
- Duplicated per-repo scripts and helpers are defects, not conveniences: if a
  helper is needed by several repos, put one canonical copy in the shared home
  and point at it instead of copy-pasting (FS-166).
