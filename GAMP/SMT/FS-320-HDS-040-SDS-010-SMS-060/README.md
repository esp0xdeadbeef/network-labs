# SMT Construction Row: FS-320-HDS-040-SDS-010-SMS-060

Canonical SMS: `the platform GAMP/SMS/FS-320-HDS-040-SDS-010-SMS-060.md`

Status: OK - construction-only.

Construction test: `tests/FS-320-HDS-040-SDS-010-SMS-060.sh`.

The row proves canonical interface-role classification for a compiled lab
scenario. A realized canonical bundle carries explicit WAN, transit,
local-adapter, and uplink role facts; the NixOS renderer resolves the core's
WAN and transit interfaces and the access space's local-adapter and transit
interfaces from those facts, and the full host render succeeds without
reinterpreting the layout. The negative control supplies `sourceKind` tokens
with no explicit role contract and proves the renderer fails with the
missing-CPM-role diagnostic instead of deriving roles from taxonomy tokens.

Title slug: `nixos-interface-role-classification`
