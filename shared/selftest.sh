#!/usr/bin/env bash
# Hermetic self-check for the shared network-* runner/hook/Python plumbing
# (FS-166/FS-981). Never touches the real workspace.
set -euo pipefail
here="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/var/tmp}/network-shared-selftest.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

python3 "$here/python/test_network_plumbing.py"

mkdir -p "$tmp/ws/network-aaa/tests" "$tmp/ws/network-bbb/tests" "$tmp/ws/network-empty" "$tmp/ws/nixos"
cat > "$tmp/ws/network-aaa/tests/test-pwd.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
[ "$PWD" = "$(cd "$(dirname "$0")/.." && pwd)" ] || { echo "wrong cwd: $PWD" >&2; exit 1; }
echo PASS-aaa
SH
cat > "$tmp/ws/network-bbb/tests/test_ok.py" <<'PY'
import pathlib, sys
assert pathlib.Path.cwd().name == "network-bbb", pathlib.Path.cwd()
assert pathlib.Path("tests").is_dir()
print("PASS-bbb")
PY
chmod +x "$tmp/ws/network-aaa/tests/test-pwd.sh"

out="$(cd "$tmp" && NETWORK_WORKSPACE_ROOT="$tmp/ws" "$here/run-all-tests.sh")"
grep -q '^=== network-aaa ===$' <<<"$out"
grep -q '^=== network-bbb ===$' <<<"$out"
grep -q 'PASS-aaa' <<<"$out"
grep -q 'PASS-bbb' <<<"$out"
! grep -q 'network-empty' <<<"$out"

# Zero discovered repositories must fail, never print PASS.
if ( cd "$tmp" && NETWORK_WORKSPACE_ROOT="$tmp/none" "$here/run-all-tests.sh" >"$tmp/zero.out" 2>&1 ); then
  echo "FAIL: zero-repo discovery returned success" >&2
  exit 1
fi
grep -q 'FAIL: no network-\* repositories' "$tmp/zero.out"
! grep -q '^PASS' "$tmp/zero.out"

# A failing test must propagate a non-zero exit.
cat > "$tmp/ws/network-bbb/tests/test_fail.sh" <<'SH'
#!/usr/bin/env bash
exit 7
SH
if ( cd "$tmp" && NETWORK_WORKSPACE_ROOT="$tmp/ws" "$here/run-all-tests.sh" >"$tmp/fail.out" 2>&1 ); then
  echo "FAIL: failing test returned success" >&2
  exit 1
fi
grep -q 'FAIL: tests/test_fail.sh' "$tmp/fail.out"

# Staged Nix parse hook parses valid Nix and rejects malformed Nix.
if command -v nix-instantiate >/dev/null 2>&1; then
  mkdir -p "$tmp/hook"
  ( cd "$tmp/hook" && git init -q . && git config user.email test@example.invalid && git config user.name test )
  printf '{ ok = 1; }\n' > "$tmp/hook/ok.nix"
  ( cd "$tmp/hook" && git add ok.nix && "$here/pre-commit-nix-parse.sh" >/dev/null )
  printf '{ broken = ; }\n' > "$tmp/hook/bad.nix"
  if ( cd "$tmp/hook" && git add bad.nix && "$here/pre-commit-nix-parse.sh" >/dev/null 2>&1 ); then
    echo "FAIL: hook accepted malformed Nix" >&2
    exit 1
  fi
fi

echo "PASS network shared selftest"
