#!/usr/bin/env bash
# Shared canonical network-* contract test runner (FS-166/FS-981).
#
# usage: run-all-tests.sh [repo-name ...] [--repo-dir <path>]
#   With no repo arguments it discovers every sibling network-* checkout that
#   has a tests/ directory under the workspace root (the parent of this repo),
#   cd's into each repository and runs its tests from the repo root.
set -euo pipefail

script_dir="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
workspace_default="$(cd "$script_dir/../.." && pwd)"
workspace_root="${NETWORK_WORKSPACE_ROOT:-$workspace_default}"
repos=()
repo_dir=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo-dir) repo_dir="$2"; shift 2 ;;
    -h|--help)
      echo "usage: run-all-tests.sh [repo-name ...] [--repo-dir <path>]"
      exit 0 ;;
    *) repos+=("$1"); shift ;;
  esac
done

if [ -n "$repo_dir" ]; then
  if [ ! -d "$repo_dir/tests" ]; then
    echo "FAIL: $repo_dir has no tests directory" >&2
    exit 1
  fi
  repos=("$repo_dir")
elif [ ${#repos[@]} -eq 0 ]; then
  mapfile -t repos < <(
    find "$workspace_root" -maxdepth 1 -mindepth 1 -type d -name 'network-*' \
      -exec test -d '{}/tests' \; -printf '%f\n' 2>/dev/null | sort
  )
  if [ ${#repos[@]} -eq 0 ]; then
    echo "FAIL: no network-* repositories with a tests directory under $workspace_root" >&2
    exit 1
  fi
fi

if ! command -v nix >/dev/null 2>&1; then
  export PATH="$HOME/.nix-profile/bin:/nix/var/nix/profiles/default/bin:$PATH"
fi

fail=0
for name in "${repos[@]}"; do
  dir="$name"
  case "$name" in
    /*) dir="$name" ;;
    *) dir="$workspace_root/$name" ;;
  esac
  if [ ! -d "$dir/tests" ]; then
    echo "== $name: no tests directory" >&2
    fail=1
    continue
  fi
  echo "=== $name ==="
  mapfile -t tests < <(find "$dir/tests" -maxdepth 1 -type f \( -name 'test-*.sh' -o -name 'test_*.sh' -o -name 'test_*.py' \) | sort)
  if [ ${#tests[@]} -eq 0 ]; then
    echo "FAIL: $name has no tests" >&2
    fail=1
    continue
  fi
  for test in "${tests[@]}"; do
    rel="${test#"$dir"/}"
    echo "=== $rel ==="
    case "$test" in
      *.py) ( cd "$dir" && python3 "$rel" ) || { echo "FAIL: $rel" >&2; fail=1; } ;;
      *.sh) ( cd "$dir" && bash "$rel" ) || { echo "FAIL: $rel" >&2; fail=1; } ;;
    esac
  done
done
if [ "$fail" -ne 0 ]; then
  echo "FAIL: one or more network-* test suites failed" >&2
  exit 1
fi
echo "PASS: all network-* test suites"
