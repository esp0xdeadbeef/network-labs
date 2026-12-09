# SMT Construction Row: FS-400-HDS-010-SDS-010-SMS-010

Canonical SMS: `the platform GAMP/SMS/FS-400-HDS-010-SDS-010-SMS-010.md`

Status: OK - construction-only.

Construction test: `tests/FS-400-HDS-010-SDS-010-SMS-010.sh`.

The row proves the explicit IPv6 mode gate on a constructed scenario. A ULA
tenant without a selected NAT66 egress fails closed with
`nat66-explicit-selection-required` and emits no ULA NAT66 record. The same
scenario with the model's NAT66 selection added emits the `ula-nat66` record.
No renderer or lab default is consulted.

Title slug: `ipv6-internet-mode-selection`
