#!/usr/bin/env bash
# GAMP-ID: RTM-GUARD-LABS-FS-780-HDS-010-SDS-020-SMS-010-LAB-INVENTORY-DERIVED-P2P-BINDINGS-CONTRACT-INVENTORY-NO-SYNTHETIC-DEFAULT-CONTAINERS-001
set -euo pipefail

repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel 2>/dev/null || cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"

mapfile -t hits < <(
  find "${repo_root}/examples" "${repo_root}/labs" \
    -type f \( -name 'inventory*.nix' -o -name 'getInventory*.nix' -o -name 'getResolvedInventory*.nix' \) \
    -print0 2>/dev/null \
    | xargs -0 -r rg -n 'containers[[:space:]]*=[[:space:]]*\{[[:space:]]*default[[:space:]]*=' || true
)

if ((${#hits[@]} > 0)); then
  cat >&2 <<'EOF'
FATAL inventory-no-synthetic-default-containers:
Inventory must not invent containers.default bindings for forwarding nodes.

containers.default in inventory is valid only when the forwarding model
declares a real logical container named default. A target's runtime node name
belongs in the renderer/realization target identity, not as a fake
forwarding-model container.

Remove this guard only after CPM and renderers have a first-class runtime target
name field that is not confused with logical containers.
EOF
  printf '%s\n' "${hits[@]}" | sed 's/^/FATAL inventory-no-synthetic-default-containers: /' >&2
  exit 1
fi

echo "PASS inventory-no-synthetic-default-containers"
