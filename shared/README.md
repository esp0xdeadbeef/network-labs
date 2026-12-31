# `network-labs/shared/` — shared network-* plumbing home

The single canonical home for **non-layer-owned test/plumbing helpers** used by
the `network-*` repository family (FS-166, FS-981). `network-labs` is already a
sibling checkout and flake input for the layer repos, so every existing CI
workflow can consume these files without adding an unmerged branch dependency.

Network semantics (routes, routing style, loopbacks, NAT/NAT66, DNS policy,
firewall allows, prefixes) stay in their owning layer; only generic test,
plumbing and flake-boilerplate helpers live here.

| Path | Consumer | Role |
| --- | --- | --- |
| `run-all-tests.sh` | `network-*/run-all-tests.sh` shims | discovers `network-*/tests`, `cd`s into each repo, propagates failures and fails when zero repos are found |
| `pre-commit-nix-parse.sh` | `network-*/.githooks/pre-commit` shims | parse-checks staged `.nix` files only |
| `python/network_plumbing.py` | clabgen and site-esp Python tools | generic dict/list/string coercers and POSIX shell quoting |
| `python/test_network_plumbing.py` | shared selftest | assert-based helper check |
| `flake-fragment.nix` | network-* `flake.nix` files | shared systems list, `forAllSystems` helpers and `mkTestShell` |
| `selftest.sh` | CI / verification | hermetic runner, hook and Python helper checks |
| `check-reuse.sh` | verification | workspace structural dedup guard |

## Consumption contract

- Shell shims resolve `../network-labs/shared/...` from the sibling checkout;
  existing CI workflows already clone `network-labs`.
- Flake imports resolve `${network-labs}/shared/flake-fragment.nix` through the
  pinned `network-labs` flake input. After the shared-home change merges to
  `network-labs` `main`, refresh each repo's `flake.lock` (`nix flake update
  network-labs`) before applying its refactor patch; the review patches in
  `nixos/patches/network-reuse/` are ordered that way and do not depend on any
  unmerged `nixos` branch.
- Python renderer/tool consumers add `../network-labs/shared/python` (or the
  `network-labs` flake input path) to `PYTHONPATH`/`sys.path` and import
  `network_plumbing`; no repo keeps a second copy.

## Audit table

See `docs/network-code-reuse-audit.md` in the `nixos` repository.
