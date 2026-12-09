#!/usr/bin/env bash
# GAMP-ID: FS-173-HDS-010-SDS-010-SMS-070
# GAMP-FS: FS-173
# GAMP-TRACE: FS-173-HDS-010-SDS-010-SMS-070
# GAMP-SCOPE: software-module-test
#
# SPEC:   the platform FS-173-HDS-010-SDS-010-SMS-070 row named by GAMP-TRACE
# OWNER:  network-labs
# MODULE: the labs row of the FS-173 layer boundary contract
#
# positive   every evidence target consumes the one validated bundle identity,
#            and the comparison reports that identity
# negative   raw CPM supplied as the renderer input produces the scheme's named
#            diagnostic RV_RAW_CPM_INPUT and a non-zero exit
# recovery   the same case recovers through --recover-case
set -euo pipefail

repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)}"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "${tmp_dir}"' EXIT

fail() {
  printf 'FAIL labs-boundary: %s\n' "$*" >&2
  exit 1
}

posture="$(nix build --no-link --print-out-paths "${repo_root}#fs540-peer-posture")"
runner="$(nix build --no-link --print-out-paths "${repo_root}#validation-scheme")/bin/network-validation-scheme"

# --- positive control -------------------------------------------------------
jq -e '
  .fs540PeerComparison as $p
  | ($p.bundleIdentity | length) == 64
  and ($p.inputBundleIdentities | length) > 0
  and all($p.inputBundleIdentities[];
      . == $p.bundleIdentity
    )
  and $p.canonicalPortable == true
' "${posture}" >/dev/null || fail "the evidence targets did not consume one validated bundle identity"

jq -e '
  .fs540PeerComparison.postures as $postures
  | ($postures | length) > 0
  and all($postures[]; . == ($postures.nixos))
' "${posture}" >/dev/null || fail "the lab compared postures that do not describe the same modelled facts"

# --- seeded negative: raw CPM in place of a validated bundle ----------------
jq -e '
  .seededNegativeCases["RV-N1"]
  | .expectedDiagnostic == "RV_RAW_CPM_INPUT" and .expectedExit != 0
' "${posture}" >/dev/null || fail "the scheme no longer carries the raw-CPM seeded negative"

set +e
"${runner}" --negative-case RV-N1 >"${tmp_dir}/negative.out" 2>"${tmp_dir}/negative.err"
negative_rc=$?
set -e

((negative_rc != 0)) || fail "the raw-CPM input was accepted instead of failing closed"
grep -Fq 'RV_RAW_CPM_INPUT' "${tmp_dir}/negative.err" \
  || fail "the rejection did not carry RV_RAW_CPM_INPUT
$(cat "${tmp_dir}/negative.err")"

# --- recovery: the same case recovers with the validated bundle -------------
if ! "${runner}" --recover-case RV-N1 >"${tmp_dir}/recovery.out" 2>"${tmp_dir}/recovery.err"; then
  fail "the raw-CPM case did not recover through --recover-case:
$(cat "${tmp_dir}/recovery.err")"
fi

echo "PASS labs-boundary"
