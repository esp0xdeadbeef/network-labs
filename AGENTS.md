# AGENTS.md: example normalization rules

## Goal

Normalize every example under `examples/` into full standalone files:

* `intent.nix`
* `inventory-clab.nix`
* `inventory-nixos.nix`

Each example must be copyable and understandable without importing files from another example, local helper files, per-folder include files, or shared helper files.

## Current state before cleanup

There are currently 19 example directories under `examples/`.

Most examples are split across renderer-specific inventory files:

* `inventory-base.nix`
* `inventory-clab.nix`
* `inventory-nixos.nix`

Two examples currently only use `inventory-nixos.nix`:

* `tri-site-dual-wan-overlay-integration-static`
* `tri-site-dual-wan-overlay-integration-bgp`

A shared helper is imported by many examples:

* `examples/_shared-inventory-clab.nix`

Some examples also import files from other example directories:

* `examples/dual-wan-branch-overlay-bgp/inventory-base.nix` imports `examples/dual-wan-branch-overlay/inventory-base.nix`
* `examples/dual-wan-branch-overlay-bgp/inventory-nixos.nix` imports `examples/dual-wan-branch-overlay/inventory-nixos.nix`
* `examples/dual-wan-branch-overlay-bgp/intent.nix` imports `examples/dual-wan-branch-overlay/intent.nix`

The controlled SAT source is `GAMP/SAT/`, not an example. Do not treat it as an
example-normalization target. The root-level `sat/` path is legacy and must not
be used for new evidence or tests.

These example imports are the known sources of non-self-contained example behavior.

## Normalization rules

Before deleting or renaming anything:

1. Preserve existing case coverage, including:

   * single-WAN
   * dual-WAN / multi-WAN
   * BGP
   * VLAN trunking
   * overlays
   * dedicated transit lanes
   * renderer-specific inventory coverage
2. Inline shared helper content into the affected examples.
3. Inline cross-example imports into the importing example.
4. Keep renderer-specific inventory differences in full standalone renderer inventory files.
5. Ensure every example directory contains exactly the expected full files:

   * `intent.nix`
   * `inventory-clab.nix`
   * `inventory-nixos.nix`
6. Do not model BGP versus static routing as a single global example-wide switch. The routing choice must be expressible per relevant P2P link, because some links may need BGP while others remain static.
7. Keep core WAN-side behavior explicit in the example data. Do not hide core WAN-side routing behind normalization helpers or inferred defaults.

## Files that may be removed after inlining

These transitional helper files MUST be removed after their content has been folded into the final self-contained examples:

* `inventory-base.nix`
* `inventory.nix`
* `inventory-static.nix`
* `inventory-parts/`
* `profiles/`
* `examples/_shared-inventory-clab.nix`

Do not remove the required final files:

* `intent.nix`
* `inventory-clab.nix`
* `inventory-nixos.nix`

## Routing-mode requirements

BGP/static selection must remain granular enough to describe mixed routing modes inside one example.

Required behavior:

* A specific P2P link may use BGP.
* A different P2P link in the same example may use static routing.
* The example must not require choosing either “all BGP” or “all static” globally.
* Core WAN-side routing must stay hardcoded/explicit where required by the topology.

This prevents normalization from accidentally reducing coverage for mixed static/BGP cases.

## Expected end state

Each directory under `examples/` must be self-contained:

```text
examples/<case>/
├── intent.nix
├── inventory-clab.nix
└── inventory-nixos.nix
```

These must be full files, not thin wrappers around per-folder references or helper imports.

No example may import:

* another example directory
* `_shared-inventory-clab.nix`
* `inventory-base.nix`
* `inventory-static.nix`
* `inventory.nix`
* local helper files or directories such as `inventory-parts/`, `profiles/`
* local per-folder reference files used only to assemble the expected full files

Generated examples must still be readable Nix attrsets. Do not use `builtins.fromJSON`
payloads to compress example or lab files; compact ordinary Nix formatting is fine.

## Commit message

Normalize examples into standalone intent and inventory files

## CI: check the last GitHub Actions run, then fix what it reports

GitHub Actions is the source of truth for whether this repository is healthy.
The workflows live in `.github/workflows/`.

`tests-matrix.yml` runs on every push to `main`, and on demand. It is the only
workflow: one job per test, discovered from the repository's own contract, with the
flake check as the job every test job waits behind -- a commit that does not evaluate
never starts 288 test jobs, and "CI is green" cannot mean "the flake evaluates" while
the tests are still running. A test that fails is the answer for that commit.

`flake-lock-update.yml`, where present, bumps `flake.lock` nightly and pushes
only when the flake still checks.

### Before you start, and before you call a task done

```bash
gh run list --limit 5                # newest runs first
gh run view <run-id>                 # per-job pass/fail
gh run view <run-id> --log-failed    # only the failing step's output
gh run watch <run-id>                # follow a run you just pushed
```

Do not report work as complete while the newest run on `main` is red. Quote the
run id and its conclusion in your summary.

### Reproducing a failure

Run exactly what the job runs, from the repository root:

```bash
nix flake check --no-build -L --show-trace
NETWORK_REPO_DIRECT_TEST_OK=1 ./run-all-tests.sh
```

`NETWORK_REPO_DIRECT_TEST_OK=1` is what CI sets; it silences the
"direct repo tests are partial" guard, so leaving it off changes behaviour.

### Fixing rules

1. Fix the root cause in the layer that owns the behaviour. A red job is a
   defect in this repository — never "pre-existing", "environmental", "a
   flake", or "not mine".
2. Never make a test pass by deleting it, weakening an assertion, adding a
   skip/opt-in flag, or widening an error path with `|| true`. A test that
   passes because it stopped asserting is still a failure.
3. If the documentation a test asserts is stale, update the documentation *and*
   the test to the current contract. Do not bend the code to an obsolete spec.
4. If a tool is missing from the runner, add it to the `Install test
   dependencies` step. Do not guard the test on the tool's absence.
5. Tests that need live infrastructure (containers, live hosts, secrets) stay
   opt-in and must remain skipped in CI; they must not become silently passing
   because the environment lacks them.

## Private repositories

A public tree must not name a private repository anywhere: code, tests,
generated GAMP rows, or spec files. The canonical GAMP mirror is an optional
input supplied through `CANONICAL_GAMP_ROOT`, never a hardcoded sibling path,
and this workflow neither clones it nor carries a token for it.

Case implementations that live in the mirror stay there. A public tree carries
at most a dispatcher entrypoint, never a copy of the case, and must not warn
about the mirror by name.

`tests/test-no-private-mirror-reference.sh` enforces this across the catalog and
every public `network-*` checkout. It fails on a literal private repository name
or on a GitHub token literal, and it reports `file:line` without echoing the
matched value.

## Execution boundary on catalog rows

A row whose executable check runs outside this catalog's workspace (for
example, a spec-authoring check that needs an external GAMP mirror) declares
`executionBoundary = "external"` in its `HDS/…/default.nix` row. Such a row
must not expose a `tests/<trace>.sh` entrypoint: the catalog carries the claim
and its evidence, and FS-981 counts it in a separate bucket instead of
pretending it is runnable here. A row with a local or public implementation
must not set the field.


## Fix It Upstream On `main` — Do Not Stop At "Blocked"

A lab-source, example, or controlled validation surface that cannot express a
fact is **never** a resting point. "Leave the row blocked and hand back" and
"note it blocked and stop" are the failure this rule removes.

- **Fix the owning layer, on `main`, in this lane.** When a lab source or example
  exposes a missing fact, walk `URS -> FS -> HDS -> SDS -> SMS -> CMC` to the
  lowest layer that is actually wrong and fix it there — the spec, then the
  producer/model/schema, then the renderer — on the branch that lands on `main`,
  then re-run the lab source against it. Do not normalize the example or fixture
  into a workaround, and do not model it around a missing fact.
- **A blocked row is an open lane, not a finished one.** Recording the exact
  missing harness/host/command is required, but a clean `git status` with the gap
  still open is `COMMIT_BLOCKED`. The upstream fix and the lab change are the same
  unit of work.
- **Only genuine, user-owned or hardware blocks stop.** URS/FS changes
  (`URS_FS_CHANGE_REQUIRED`) and a missing live host/credential are the only
  acceptable stops. A missing CPM field, schema shape, or SMS predicate is
  supplier-owned and fixed now on `main`.
- **Never evade the check to look done.** No fixture hint, no inferred default, no
  `builtins.fromJSON` payload, no split string, no skipped assertion, no
  `|| true`. A row that passes because it stopped asserting is still red.
