#!/usr/bin/env bash
# GAMP-SCOPE: runner-only; not SMT acceptance evidence
#
# Emit the `nixpkgs#<attr>` and `<nixpkgs>.legacyPackages.<attr>` requests the
# test suites make, as `attr<TAB>flake-root` lines. The caller evaluates each
# attribute against the flake root it came from, because a case that runs in a
# sibling checkout reads that sibling's private flake.lock.
#
# Usage: warm-nixpkgs-attrs.sh <repo-root> [<flake-archive.json>]
#
# The archive is the JSON `nix flake archive` writes for this repository; its
# `path` values are the input source trees the matrix checks out beside the
# repository under test. Without it only <repo-root>/tests is read.
set -euo pipefail

repo_root="${1:?usage: warm-nixpkgs-attrs.sh <repo-root> [<flake-archive.json>]}"
archive="${2:-}"

# The regex sees fragments too: `${system}`, `currentSystem}` and `path` are
# not attribute paths, and `nix eval` would spend a process discovering that.
keep_attr() {
  case "$1" in
    "" | "..." | "\${system}" | "currentSystem}" | "withPackages" | "system}" | "path") return 1 ;;
    x86*) return 1 ;;
    *) return 0 ;;
  esac
}

emit_tests() {
  local root="$1"
  local tests="${root}/tests"
  [[ -d "${tests}" ]] || return 0

  local attr
  while IFS= read -r attr; do
    if keep_attr "${attr}"; then
      printf '%s\t%s\n' "${attr}" "${root}"
    fi
  done < <(grep -rhoIE 'nixpkgs#[A-Za-z0-9._-]+' "${tests}" 2>/dev/null \
    | sed 's/^nixpkgs#//' || true)

  while IFS= read -r attr; do
    if keep_attr "${attr}"; then
      printf '%s\t%s\n' "${attr}" "${root}"
    fi
  done < <(grep -rhoIE 'legacyPackages\.[A-Za-z0-9.${}]+' "${tests}" 2>/dev/null \
    | sed 's/.*\.//' || true)
}

{
  emit_tests "${repo_root}"

  # EVERY INPUT'S TESTS, NOT JUST THIS REPOSITORY'S.
  #
  # The matrix runs a sibling's case in the sibling's checkout, so the case's
  # `nix build ... nixpkgs#<attr>` is evaluated against the sibling's lock. The
  # archive names each input's source tree; read the requests from there and
  # return the root so the caller evaluates the attr the way that case will.
  if [[ -n "${archive}" && -s "${archive}" ]]; then
    while IFS= read -r input_root; do
      [[ -n "${input_root}" ]] || continue
      [[ -f "${input_root}/flake.nix" ]] || continue
      [[ "${input_root}" == "${repo_root}" ]] && continue
      emit_tests "${input_root}"
    done < <(jq -r '[.. | .path? // empty] | unique | .[]' "${archive}" 2>/dev/null || true)
  fi

  # Renderer-generated scripts name these in s88/, not in tests/. Warming them
  # by name is the established contract (see the matrix workflow).
  for attr in bash coreutils iproute2 python3Minimal; do
    printf '%s\t%s\n' "${attr}" "${repo_root}"
  done
} \
  | awk -F'\t' 'NF == 2 && $1 != "" && $2 != ""' \
  | sort -u
