# Lab scenario constructors

`lib/lab` builds behavioural lab scenarios from a small delta instead of copying
the staged fabric into every test. The default chain is:

```text
wan -> upstream-selector -> policy -> downstream-selector -> access
```

Each module adds one concern:

- `base.nix` — chain, addressing pools, and the realization inventory derived
  from the compiled/forwarding model.
- `tenant.nix` — tenant prefixes and access attachments.
- `relation.nix` — allow, external, cross-tenant, and public-ingress tuples.
- `bgp.nix` — FS-481 BGP selection, TCP/179 control-plane traffic type, and the
  inventory BGP mechanism facts.
- `dns.nix` — the modelled site resolver service and tenant resolver relations.
- `nat.nix` — explicit uplink NAT44/NAT66 selection.  `nat = "none"`,
  `"nat44"`, `"nat66"`, and `"nat44+nat66"` are the only accepted modes; an
  unknown mode fails closed instead of silently selecting NAT44.

A scenario supplies only its delta, plus the FS rows and optional full trace it
proves:

```nix
lab.build {
  name = "bgp-dual-wan";
  fs = [ "FS-481" ];
  trace = "FS-481-HDS-010-SDS-010-SMS-010";
  wan = "dual";
  routing = "bgp";
  tenants = [ "clients" "dmz" ];
}
```

`fs` is required and every entry must be an exact `FS-NNN` id. `trace` is the
full row id when the scenario proves an SMS row, and its `FS-NNN` prefix must be
one of the declared `fs` rows. The compiled scenario carries both under
`references`, so a test can assert the contract identity it exercised.

The flake exposes the constructors per system as
`libBySystem.<system>.lab.scenario`, `.compile`, and `.build`. `compile`
runs the pinned compiler, forwarding model, control-plane model, and
realization model; `build` is `compile (scenario args)`.

The first behavioural slice is:

| Scenario | Test | FS reference |
| --- | --- | --- |
| `bgp-dual-wan` | `tests/FS-481-HDS-010-SDS-010-SMS-010.sh` | FS-481 |
| `dns-no-public-fallback` | `tests/FS-540-HDS-010-SDS-010-SMS-010.sh` | FS-540, FS-550 |
| `tenant-isolation` | `tests/FS-310-HDS-040-SDS-010-SMS-100.sh` | FS-310 |
| `public-ingress` | `tests/FS-210-HDS-010-SDS-010-SMS-020.sh` | FS-210 |

The FS-481 slice asserts the selected BGP routing mode, both WAN exits, and the
declared BGP control-plane traffic type (TCP port 179 for IPv4 and IPv6). Its
static negative control proves the routing mode and the control-plane traffic
type are absent when BGP is not selected.

Each test also evaluates a negative-control scenario (static instead of BGP, a
public resolver endpoint, a cross-tenant allow, or no public-ingress delta) and
proves the positive assertion fails for that mutated scenario.

Run the vertical slice directly from the repository root:

```sh
bash tests/FS-481-HDS-010-SDS-010-SMS-010.sh   # bgp-dual-wan
bash tests/FS-540-HDS-010-SDS-010-SMS-010.sh   # dns-no-public-fallback
bash tests/FS-310-HDS-040-SDS-010-SMS-100.sh   # tenant-isolation
bash tests/FS-210-HDS-010-SDS-010-SMS-020.sh   # public-ingress
```

Each script recompiles both its positive scenario and its mutated negative
control, so the PASS line is evidence that the behavior predicate is sensitive
to the modeled delta. The full local sweep is:

```sh
NETWORK_REPO_DIRECT_TEST_OK=1 TEST_JOBS=2 TEST_FAIL_FAST=0 bash tests/test.sh
```

## Independent mutation check

The negative control inside each test proves the predicate reacts to the
scenario delta. To prove that from outside the test as well, mutate a scratch
clone of the constructor and run the same entrypoint:

```sh
scratch="$(mktemp -d)"
git clone --quiet "$(git rev-parse --show-toplevel)" "$scratch/network-labs"
sed -i 's/^  enabled = routing == "bgp";$/  enabled = false;/' \
  "$scratch/network-labs/lib/lab/bgp.nix"
(cd "$scratch/network-labs" && bash tests/FS-481-HDS-010-SDS-010-SMS-010.sh)
# expected: FAIL FS-481-HDS-010-SDS-010-SMS-010 lab-bgp-dual-wan
#           "positive": false
rm -rf "$scratch"
```

The real tree is not modified. A mutation that still passes means the test is
not testing the behavior it names and must be repaired or removed.
