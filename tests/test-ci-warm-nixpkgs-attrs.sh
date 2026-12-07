#!/usr/bin/env bash
# GAMP-ID: RTM-GUARD-LABS-CI-WARM-NIXPKGS-ATTRS-001
# GAMP-SCOPE: runner-only; not SMT acceptance evidence
#
# The matrix runs cases from every sibling checkout, not only this repository.
# A sibling case can ask for a package by attribute, for example the Kea binary
# the FS-660 address-assignment case validates its generated template with.
#
# The warm step must read those requests from the sibling's `tests/` tree and
# evaluate the attribute against the sibling's own flake, because the sibling's
# private `flake.lock` is the pinning authority when the case runs there. This
# test pins the discovery half: given a lab tree and an archive of input paths,
# the helper must emit an `attr<TAB>flake-root` pair for every attribute the
# input trees name, not only for this repository's tests.
#
# No Nix process and no store are needed; the fixture trees are enough.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
helper="${repo_root}/scripts/lib/warm-nixpkgs-attrs.sh"

fail() {
  echo "FAIL test-ci-warm-nixpkgs-attrs: $*" >&2
  exit 1
}

[[ -f "${helper}" ]] || fail "missing ${helper}"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "${tmp_dir}"' EXIT

lab_root="${tmp_dir}/network-labs"
renderer_root="${tmp_dir}/network-renderer-nixos"
clab_root="${tmp_dir}/network-renderer-containerlab-linux-backend"
mkdir -p "${lab_root}/tests" "${renderer_root}/tests/lib/shared" "${clab_root}/tests/lib"
touch "${lab_root}/flake.nix" "${renderer_root}/flake.nix" "${clab_root}/flake.nix"

# The attribute names are printf arguments, not literals: this test lives in the
# tree the warm step scans, and a fixture that spells a request in full would be
# indistinguishable from a real one.
printf 'nix build --inputs-from "${repo_root}" nixpkgs#%s\n' jq \
  >"${lab_root}/tests/local-jq.sh"

# The FS-660 address-assignment case asks for Kea this way.
printf 'kea_out="$(nix build --inputs-from "${repo_root}" --no-link --print-out-paths nixpkgs#%s)"\n' kea \
  >"${renderer_root}/tests/lib/shared/kea-dhcpv6-render.sh"

# A sibling case may use the other spelling the warm step already supports.
{
  printf 'nix shell --inputs-from "${repo_root}" nixpkgs#%s --command yq .\n' yq-go
  printf "nix build --expr '... .legacyPackages.\${builtins.currentSystem}.%s'\n" radvd
} >"${clab_root}/tests/lib/ingress.sh"

archive="${tmp_dir}/flake-archive.json"
cat >"${archive}" <<EOF
{
  "inputs": {
    "network-labs": { "path": "${lab_root}" },
    "network-renderer-nixos": { "path": "${renderer_root}" },
    "network-renderer-containerlab-linux-backend": { "path": "${clab_root}" }
  }
}
EOF

out="$(bash "${helper}" "${lab_root}" "${archive}")"
tab=$'\t'

expect_pair() {
  local attr="$1" root="$2"
  grep -Fxq "${attr}${tab}${root}" <<<"${out}" \
    || {
      echo "FAIL test-ci-warm-nixpkgs-attrs: ${attr} was not discovered from ${root}" >&2
      echo "--- helper output ---" >&2
      printf '%s\n' "${out}" >&2
      echo "---------------------" >&2
      exit 1
    }
}

# This repository's own tests keep working.
expect_pair jq "${lab_root}"
# The FS-660 case's package request is read from the sibling that owns it.
expect_pair kea "${renderer_root}"
# Both spellings, from a different sibling.
expect_pair yq-go "${clab_root}"
expect_pair radvd "${clab_root}"
# The renderer-generated script toolchain remains warmed by name.
expect_pair bash "${lab_root}"

# The workflow must call this helper with the archive the `list` job produced;
# otherwise the discovery is dead code.
grep -q 'scripts/lib/warm-nixpkgs-attrs.sh' "${repo_root}/.github/workflows/tests-matrix.yml" \
  || fail "the matrix workflow does not call scripts/lib/warm-nixpkgs-attrs.sh"
grep -q 'warm-nixpkgs-attrs.sh "${PWD}"' "${repo_root}/.github/workflows/tests-matrix.yml" \
  || fail "the matrix workflow does not pass the repository root to the warm helper"
grep -q 'warm-nixpkgs-attrs.sh.*flake-archive.json' "${repo_root}/.github/workflows/tests-matrix.yml" \
  || fail "the matrix workflow does not pass the archived input paths to the warm helper"

echo "PASS test-ci-warm-nixpkgs-attrs"
