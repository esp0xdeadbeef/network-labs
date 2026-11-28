# FS-050-HDS-010-SDS-010

SDS template row for protected inventory boundary mini POCs.

This row currently maps:

- `FS-050-HDS-010-SDS-010-SMS-010` for protected inventory boundary (construction-only).

FS-050 is the protected-inventory sister of FS-040 (Public Inventory Boundary).
CMC implementation is in CPM `src/cpm/secret-source-contract.nix`. The dedicated
FS-050 construction test
`tests/FS-050-HDS-010-SDS-010-SMS-010.sh` now
proves the clean protected-reference path plus seeded negatives for SN1
unauthorized consumer, SN2 plaintext leak, and protected inventory attempts to
create DNS/NAT/public exposure/trust policy.

## The content boundary: what inventory may hold, and what intent owns

This row also owns *what inventory may contain*, not only whether it may be
disclosed. The two carriers divide the facts of a site:

- `inventory` carries the facts the operator supplies and the model must
  preserve: device identity (host, management address, interfaces), hardware and
  equipment facts, keys and `sops` references, and any provider profile the
  operator downloaded.
- `intent` carries everything the model decides: topology, roles, the addressing
  it allocates (a pool, a prefix, a next hop), and the relations that follow
  from those decisions.

The model must not derive an inventory fact, and it must not accept an intent
fact that inventory tried to dictate: "inventory realizes the concrete `/32`,
the forwarding model owns the pool" is the boundary stated as an error message
in `network-control-plane-model`. A value that could be computed from intent
does not belong in inventory, and a value that cannot be known without asking
the operator does not belong in intent.

### Provenance decides the side, not the shape

Field shape cannot separate the two carriers, because an address, a key and an
endpoint appear on both sides. What separates them is **provenance** -- where the
fact came from:

- An **imported** provider profile (a downloaded WireGuard configuration: its
  endpoint, port, public key and peer addresses) is *inventory*. The operator
  supplied it, the model cannot regenerate it, and it must be preserved
  verbatim even though it contains addressing and topology-like fields.
- A **self-hosted** overlay (a VPS the operator runs, whose endpoint and keys
  the model itself derives from the site declaration and the secret store) is
  *derived from intent*. It carries the same field names, and that is why a rule
  written in terms of field shapes cannot classify it.

So a fact is inventory when its origin is the operator and intent when its
origin is the model. FS-040 and FS-050 own whether inventory may be disclosed;
this row owns which facts inventory may hold at all.
