#!/usr/bin/env bash
# GAMP-ID: RTM-GUARD-LABS-FS-040-HDS-010-SDS-010-SMS-010-INVENTORY-MODEL-BOUNDARY-001
set -euo pipefail

repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel 2>/dev/null || cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"

fail() {
  echo "FAIL inventory-model-boundary: $*" >&2
  exit 1
}

hits="$(
  rg -n \
    'wan_firewall|masquerade[[:space:]]*=|pool[[:space:]]*=[[:space:]]*\{|pd[[:space:]]*=[[:space:]]*\{|routedPrefixes\.[A-Za-z0-9_-]+[[:space:]]*=' \
    "${repo_root}/examples" "${repo_root}/labs" \
    -g 'inventory*.nix' || true
)"

if [[ -n "${hits}" ]]; then
  printf '%s\n' "${hits}" >&2
  fail "inventory must not carry WAN NAT, DHCP pool, IPv6 PD, or routed-prefix semantics"
fi

echo "PASS inventory-model-boundary"
