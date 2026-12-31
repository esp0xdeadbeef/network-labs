#!/usr/bin/env bash
# Structural code-reuse guard for the network-* workspace (FS-166/FS-981/FS-984/FS-985).
set -euo pipefail

script_dir="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
root="${1:-$(cd "$script_dir/../.." && pwd)}"
cd "$root"
rc=0
fail() { echo "FAIL: $*" >&2; rc=1; }
shopt -s nullglob

shared="$root/network-labs/shared"
[ -x "$shared/run-all-tests.sh" ] || fail "missing shared runner"
[ -x "$shared/pre-commit-nix-parse.sh" ] || fail "missing shared hook"
[ -x "$shared/selftest.sh" ] || fail "missing shared selftest"
[ -f "$shared/python/network_plumbing.py" ] || fail "missing shared python plumbing"
[ -f "$shared/flake-fragment.nix" ] || fail "missing shared flake fragment"

for f in network-*/run-all-tests.sh; do
  [ -e "$f" ] || continue
  grep -q 'network-labs/shared/run-all-tests.sh\|shared/run-all-tests.sh' "$f" || fail "per-repo runner copy: $f"
done
for f in network-*/.githooks/pre-commit; do
  [ -e "$f" ] || continue
  grep -q 'network-labs/shared/pre-commit-nix-parse.sh\|shared/pre-commit-nix-parse.sh' "$f" || fail "per-repo hook copy: $f"
done

# controlled-skip.nix is owned by network-compiler; no duplicate copies.
for f in network-*/lib/controlled-skip.nix; do
  [ "$f" = "network-compiler/lib/controlled-skip.nix" ] || fail "duplicate controlled-skip: $f"
done
[ -f network-compiler/lib/controlled-skip.nix ] || fail "missing canonical controlled-skip"
[ ! -d network-forwarding-model/implementation ] || fail "network-forwarding-model: duplicate implementation/ tree"

# No byte-identical copy of the shared Python module outside the shared home.
shared_hash="$(sha256sum "$shared/python/network_plumbing.py" | cut -d' ' -f1)"
while IFS= read -r py; do
  [ -n "$py" ] || continue
  h="$(sha256sum "$py" | cut -d' ' -f1)"
  [ "$h" = "$shared_hash" ] && fail "byte-identical python plumbing copy: $py"
done < <(find network-* -type f -name '*.py' ! -path 'network-labs/shared/python/*' 2>/dev/null)

# No per-module redefinition of the generic underscore coercers.
dup_defs="$(grep -rnE '^def (_dict|_dict_value|_string_value|_string_list|_list_strings|_sh)\(' network-* --include='*.py' 2>/dev/null \
  | grep -v '^network-labs/shared/python/network_plumbing.py:' || true)"
[ -z "$dup_defs" ] || fail "duplicate python plumbing helper definitions: $dup_defs"

# No flake.lock pins a network-* input to a local path (FS-985).
for lock in network-*/flake.lock; do
  [ -f "$lock" ] || continue
  if ! python3 - "$lock" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
bad = [name for name, node in d.get("nodes", {}).items()
       if isinstance(node, dict)
       and node.get("locked", {}).get("type") == "path"
       and (name.startswith("network-") or "network-" in str(node.get("locked", {}).get("path", "")))]
raise SystemExit(1 if bad else 0)
PY
  then fail "path-locked network input in $lock"; fi
done

# Shared model fixture helper stays in network-labs.
[ -f network-labs/tests/lib/model-fixture.sh ] || fail "missing model-fixture helper"

if [ $rc -eq 0 ]; then
  echo "PASS network code reuse (shared runner/hook/python/flake-fragment, one controlled-skip, pinned inputs)"
fi
exit $rc
