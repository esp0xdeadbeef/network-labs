# AGENTS.md: GAMP lab-source and validation rules

This directory carries controlled GAMP lab sources and validation preparation
for `network-labs`. Keep changes narrow, source-backed, and testable.

## Scope

- `../examples/` contains examples. Normalize those examples only when the
  task explicitly targets examples.
- `SAT/` is the controlled SAT source, not an example.
- `HAT/` contains host-acceptance preparation fixtures, not SAT evidence.
- `SMT/` is for GAMP-layer module-test stubs, row notes, and source-local
  construction evidence that is not live acceptance.
- `SIT/` is for GAMP-layer integration-test stubs, row notes, and locked
  source-to-artifact evidence that is not live acceptance.
- `templates/on-prem-vlan2-host-adapter/` is the mandatory on-prem host-adapter
  template for controlled GAMP validation work.
- FS-166 controlled scenarios belong under their real trace row and run through
  the root validation scheme. Do not create placeholder layer-entry templates
  or direct-renderer fixtures.
- `sat/` and `HAT/` paths at the repository root are legacy locations in this
  checkout. Do not reintroduce references to those paths when editing files
  under `GAMP/`.
- Validation indexes live in `../tests/SMT.md`, `../tests/SIT.md`,
  `../tests/HAT.md`, and `../tests/SAT.md`.
- Worker-owned GAMP validation artifacts live under
  `./GAMP/*`, not directly under
  `./*`.

Before editing, inspect the live tree instead of trusting stale counts:

```bash
find ../examples -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort
```

## Example Normalization Rules

Every example under `../examples/` must be understandable and copyable as a
standalone fixture with these files:

```text
examples/<case>/
|-- intent.nix
|-- inventory-clab.nix
`-- inventory-nixos.nix
```

Do not leave thin wrappers or imports to:

- another example directory;
- `_shared-inventory-clab.nix`;
- `inventory-base.nix`, `inventory-static.nix`, or `inventory.nix`;
- local helper directories such as `inventory-parts/` or `profiles/`;
- per-folder reference files used only to assemble the final files.

Preserve existing coverage while normalizing:

- single-WAN;
- dual-WAN or multi-WAN;
- BGP;
- VLAN trunking;
- overlays;
- dedicated transit lanes;
- renderer-specific inventory coverage.

Keep renderer-specific differences in full `inventory-clab.nix` and
`inventory-nixos.nix` files. Keep core WAN-side routing behavior explicit in
the fixture data; do not hide it behind normalization helpers, inferred
defaults, or generated JSON payloads.

Generated examples must remain readable Nix attrsets. Do not use
`builtins.fromJSON` to compress examples or lab files.

## Routing Mode Rules

BGP/static selection must be granular per relevant P2P link or uplink. Do not
model routing style as one global example-wide switch.

Required behavior:

- one P2P link may use BGP;
- another P2P link in the same example may use static routing;
- mixed static/BGP cases must stay representable;
- core WAN-side routes stay hardcoded or explicit where the topology requires
  them.

## Validation Layer Rules

SMT, SIT, HAT, and SAT are distinct validation layers. A check may support a
later layer, but it must not claim that later layer passed without that layer's
own evidence.

- SMT: module or construction checks. Examples-only SMT may inspect examples
  and distributed `network-*` module outputs, but it is not live acceptance.
- SIT: integrated artifact checks. SIT may prove a locked source/artifact chain
  is internally coherent, but it is not live hardware or site acceptance.
- HAT: host-acceptance execution on the owning host or harness. HAT fixture
  source checks are preparation only until the harness starts the substrate and
  records bounded runtime probes.
- SAT: controlled acceptance against the locked SAT source and runtime evidence.
  SAT may cite SMT, SIT, and HAT inputs, but those inputs never become SAT by
  naming alone.

Stub validation files are allowed only as placeholders that keep missing work
visible. A stub must say what evidence is missing and must not mark a row `OK`.

## Worker Test Placement

Workers must put GAMP-layer validation notes, row stubs, and evidence indexes
inside the layer directory under `GAMP/`:

```text
GAMP/SMT/
GAMP/SIT/
GAMP/HAT/
GAMP/SAT/
```

Executable repo tests that prove those rows belong in `../tests/`. Do not put
new worker evidence in legacy root-level `SMT/`, `SIT/`, `HAT/`, `SAT/`,
`sat/`, or ad hoc scratch directories.

If an SMS is specific to another repository, add the owning low-level test in
that repository as well, but also add a `network-labs/tests/` test or harness
that consumes the controlled `network-labs/GAMP/*` source. A renderer-specific
SMS is not proven by the renderer repository alone when the behavior is a lab
acceptance concern.

For example, when a NixOS renderer SMS uses this lab source, the worker must
exercise the main `network-labs` GAMP source through a real VM or harness path:

- build and boot a minimal NixOS VM that consumes `GAMP/SAT` or `GAMP/HAT`;
- or run the smallest relevant `s-router-*` harness such as `s-router-nixos`,
  `s-router-clab`, or `s-router-test-clients`;
- then record the exact command, host/VM/harness context, artifact path, and
  observed runtime result in the GAMP layer row.

Dry-run output, parser success, static grep, renderer JSON, or
`nix build --dry-run` may be prerequisite evidence, but it is not enough to
close a hardware-related SMT or SIT row.

## Live Testing Rule

Live-test every GAMP rule that can be live-tested. Use the smallest practical
setup that exercises the rule, and record the command, source path, artifact or
host context, and observed result.

For on-prem hosts, everything except Hetzner-hosted surfaces must have
`eth0.2` configured for DHCP on the host before the live run. Without that,
the host may be offline and the validation result is not meaningful.

VLAN2 missing from examples is acceptable. VLAN2 missing from controlled
`GAMP/**` validation surfaces is not acceptable. Any new GAMP validation source
that needs an on-prem host attachment must either carry an equivalent
`management` uplink or reference:

```text
GAMP/templates/on-prem-vlan2-host-adapter/inventory.nix
```

The template intentionally contains only the management uplink:

- bridge `vlan2`;
- parent `eth0`;
- VLAN ID `2`;
- IPv4 DHCP enabled;
- IPv6, Router Advertisement, DHCPv6, and DHCPv6-PD disabled.

Do not add ad hoc host bridge, WAN, or access uplinks to SMT/SIT/HAT/SAT
validation stubs. Start from the template and add only the smallest required
host adapter in the owning GAMP layer.

Do not promote source, parser, renderer, or fixture checks to live evidence.
When live testing is impossible in the current turn, leave the row or stub
blocked with the exact missing harness, host, or command.

## Focused Test Commands

From the repository root, run the behavior entrypoint that matches the edit:

```bash
tests/run-one.sh tests/FS-172-HDS-020-SDS-010-SMS-010-boundary-manifest.sh
tests/run-one.sh tests/FS-173-HDS-010-SDS-010-SMS-070.sh
tests/run-one.sh tests/FS-210-HDS-010-SDS-010-SMS-020.sh
tests/run-one.sh tests/FS-310-HDS-040-SDS-010-SMS-100.sh
tests/run-one.sh tests/FS-481-HDS-010-SDS-010-SMS-010.sh
tests/run-one.sh tests/FS-540-HDS-010-SDS-010-SMS-010.sh
```

For a broader local sweep from the repository root:

```bash
NETWORK_REPO_DIRECT_TEST_OK=1 bash tests/test.sh
```

Only run live HAT/SAT harnesses when the host prerequisites are satisfied and
the target harness is the owning runtime surface.

The tracked pre-push hook in `../.githooks/pre-push` runs the VLAN2 GAMP guard.
Enable it in this checkout with:

```bash
git config core.hooksPath .githooks
```

## Commit Message

Use this commit message for the example-normalization task:

```text
Normalize examples into standalone intent and inventory files
```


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
