#!/usr/bin/env bash
# GAMP-ID: RTM-GUARD-LABS-FS-030-HDS-010-SDS-030-SMS-010-OVERLAY-UNDERLAY-SERVICE-REACHABILITY-EXAMPLES-CLAB-NAT-UPLINK-EXAMPLES-001
set -euo pipefail
# LAB-SMT-ID: LAB-SMT-021
# LAB-SMT-SCOPE: examples-only; see tests/SMT.md

repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel 2>/dev/null || cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"

python3 - "${repo_root}" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])

expected = {
    "single-wan": ("198.51.100.1/24", "dhcp"),
    "single-wan-bgp": ("198.51.100.1/24", "dhcp"),
    "policy-any-to-any-fw": ("198.51.100.1/24", "static"),
}

for example, (address, method) in sorted(expected.items()):
    text = (root / "examples" / example / "inventory-clab.nix").read_text()
    match = re.search(r'uplink0 = \{([^{}]|\{[^{}]*\})*bridge = "br-uplink0";([^{}]|\{[^{}]*\})*\};', text)
    if not match:
        raise SystemExit(f"{example}: missing uplink0 br-uplink0 inventory")
    block = match.group(0)
    required = [
        'mode = "nat";',
        'parent = "eth0";',
        f'address = "{address}";',
        f'method = "{method}";',
    ]
    missing = [needle for needle in required if needle not in block]
    if missing:
        raise SystemExit(f"{example}: missing explicit CLAB NAT realization fields: {missing}")

print("PASS clab-nat-uplink-examples")
PY
