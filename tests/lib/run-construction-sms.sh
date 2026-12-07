#!/usr/bin/env bash
# GAMP-ID: RTM-GUARD-LABS-FS-030-HDS-010-SDS-010-SMS-010-001
set -euo pipefail

helper_path="$(readlink -f "${BASH_SOURCE[0]}")"
repo_root="$(cd "$(dirname "${helper_path}")/../.." && pwd)"
workspace_root="${NETWORK_WORKSPACE_ROOT:-$(cd "${repo_root}/.." && pwd)}"
invoked_name="$(basename "$0" .sh)"
trace_id="${1:-${invoked_name}}"

[[ "${trace_id}" == FS-*-HDS-*-SDS-*-SMS-* ]] || {
  printf 'usage: %s <full-trace-id>\n' "$0" >&2
  exit 64
}

local_case_root="${repo_root}/tests/lib/${trace_id}"
run_count=0

if [[ -d "${local_case_root}" ]] \
  && find "${local_case_root}" -maxdepth 1 \( -type f -o -type l \) -name '*.sh' -print -quit | grep -q .; then
  printf 'RUN %s: %s\n' "${trace_id}" "${repo_root}/tests/lib/run-sms-cases.sh"
  SMS_TEST_TRACE_ID="${trace_id}" bash "${repo_root}/tests/lib/run-sms-cases.sh" "${trace_id}"
  run_count=$((run_count + 1))
fi

mapfile -t candidates < <(
  {
    for repository in "${workspace_root}"/network-*; do
      [[ -d "${repository}/tests" ]] || continue
      [[ "$(realpath "${repository}")" != "$(realpath "${repo_root}")" ]] || continue
      candidate="${repository}/tests/${trace_id}.sh"
      [[ -x "${candidate}" ]] || continue
      [[ "$(readlink -f "${candidate}")" != "${helper_path}" ]] || continue
      printf '%s\n' "${candidate}"
    done
    # A canonical GAMP mirror outside this workspace may own the case; it is an
    # optional input supplied by the caller, never a repository this tree names.
    if [[ -n "${CANONICAL_GAMP_ROOT:-}" && -x "${CANONICAL_GAMP_ROOT}/tests/${trace_id}.sh" ]]; then
      printf '%s\n' "${CANONICAL_GAMP_ROOT}/tests/${trace_id}.sh"
    fi
  } | LC_ALL=C sort -u
)

((${#candidates[@]} > 0 || run_count > 0)) || {
  printf 'FAIL %s: no canonical construction implementation found under %s/network-*/tests\n' \
    "${trace_id}" "${workspace_root}" >&2
  exit 1
}

# This row is explicitly live-flagged: its only closing evidence is a focused
# probe executed on s-router-clab, and the case blocks on ssh until that host
# answers. Run as a plain suite member it would hang the whole run, so the live
# half is opt-in, following the same convention as the other live evidence
# commands in run-all-tests.sh. Construction contract checks still run by
# default.
live_skip="0"
if [[ "${NETWORK_LABS_RUN_SMT_LIVE_CHECKS:-0}" != "1" ]]; then
  live_skip="1"
fi

# A path input override is applied to the candidate's nix commands through a
# wrapper, never by rewriting the candidate's flake.lock. The wrapper directory
# is scratch space and is removed with the case.
cpm_wrapper_dirs=()
cleanup_cpm_wrappers() {
  local dir
  for dir in "${cpm_wrapper_dirs[@]}"; do
    [[ -n "${dir}" ]] && rm -rf "${dir}"
  done
}
trap cleanup_cpm_wrappers EXIT
cpm_wrapper_bin() {
  local dir
  dir="$(mktemp -d "${TMPDIR:-/tmp}/cpm-override.XXXXXX")"
  ln -s "${repo_root}/tests/lib/bin/nix-cpm-override" "${dir}/nix"
  cpm_wrapper_dirs+=("${dir}")
  CPM_WRAPPER_BIN="${dir}"
}

for candidate in "${candidates[@]}"; do
  printf 'RUN %s: %s\n' "${trace_id}" "${candidate}"
  candidate_repo="$(cd "$(dirname "${candidate}")/.." && pwd)"
  # The sibling's own test tooling (`flake-archive-offline` and friends) lives in
  # its `tests/lib/bin` and the cases call it by bare name. The sibling's runner
  # exports that directory; running the case with a plain `bash` here did not, so
  # a case that passes under `network-forwarding-model/tests/run-one.sh` died
  # here with
  #
  #   .../FS-180-HDS-010-SDS-010-SMS-010-return-behavior-authority.sh: line 37:
  #   flake-archive-offline: command not found
  #
  # which the dispatcher then reported as the whole row's verdict (exit 127).
  # A case must see the same tools it sees in its own repository.
  candidate_tool_path="${candidate_repo}/tests/lib/bin"
  case ":${PATH}:" in
    *":${candidate_tool_path}:"*) sibling_path="${PATH}" ;;
    *) sibling_path="${candidate_tool_path}:${PATH}" ;;
  esac
  # THE LAB ROOT LOCK IS THE REVISION ROOT FOR THIS CROSS-REPOSITORY CASE.
  #
  # The candidate runs `nix` from its own checkout, so it reads that checkout's
  # private flake.lock. For this trace that lock pinned CPM 276cd70 while the
  # lab root lock already pinned the CPM revision carrying the lane-table fix:
  # the case failed with "lane 's-router-access-admin' ... publishes tableId
  # 1001, but the modeled canonical routes for that lane install tables 1007"
  # against a model the lab did not select. Bind the candidate's CPM input to
  # the sibling checkout this lab lock materialised, so the case tests the
  # dependency graph the run declares. This changes no case assertion.
  #
  # THE SAME PRIVATE-LOCK DRIFT IS NOT UNIQUE TO FS-370.
  #
  # Every candidate runs `nix` from its own checkout, so it reads that checkout's
  # private flake.lock. Those private locks lag the lab root lock: FS-540 read
  # the same CPM 276cd70 and failed with lane 's-router-access-dmz' publishing
  # tableId 1005 while no modeled canonical route installed that lane's default.
  # The lab root lock already names the CPM revision carrying the fix. Apply the
  # lab's selected CPM to every other candidate that declares the input, so each
  # case tests the dependency graph the run declares. This changes no assertion.
  #
  # BIND IT AT EVALUATION TIME, NOT BY REWRITING THE CANDIDATE'S LOCK.
  #
  # The harness used to run `nix flake lock --override-input ... path:` here.
  # That writes the candidate's tracked flake.lock, which CI must not do: the
  # lock is the owning repository's, a post-run check fails a rewritten one, and
  # the warm cache is keyed on it. The wrapper below adds the same override (and
  # --no-write-lock-file) to every flake-evaluating nix command the case runs, so
  # the evaluation still sees the lab CPM and the committed lock stays untouched.
  cpm_override=0
  lab_cpm=""
  if [[ "${trace_id}" == "FS-370-HDS-010-SDS-010-SMS-120" ]] \
     && [[ -d "${workspace_root}/network-control-plane-model" ]]; then
    cpm_override=1
  elif [[ "${trace_id}" != "FS-370-HDS-010-SDS-010-SMS-120" ]] \
     && [[ -d "${workspace_root}/network-control-plane-model" ]] \
     && [[ -f "${candidate_repo}/flake.nix" ]] \
     && grep -qE '^[[:space:]]*network-control-plane-model[[:space:]]*(\.url|=)' \
          "${candidate_repo}/flake.nix"; then
    cpm_override=1
  fi
  cpm_override_real_nix=""
  if (( cpm_override )); then
    lab_cpm="$(readlink -f "${workspace_root}/network-control-plane-model")"
    cpm_override_real_nix="$(command -v nix)"
    cpm_wrapper_bin
    sibling_path="${CPM_WRAPPER_BIN}:${sibling_path}"
    printf 'BIND %s: network-control-plane-model -> %s (evaluation-time override, lock not written)\n' \
      "${trace_id}" "${lab_cpm}"
  fi
  (
    cd "${candidate_repo}"
    # Publish the labs checkout under both names the sibling suites read. A
    # delegating case in another repository resolves it as NETWORK_LABS_ROOT;
    # the shared dispatchers here historically exported only NETWORK_LABS_PATH,
    # so those cases silently fell back to a nonexistent sibling path and
    # failed on inputs that were present all along.
    #
    # Drop SMS_TEST_REPO_ROOT for the same reason: it names the repository that
    # owns the case, and this case belongs to the sibling, not to network-labs.
    # Leaving it set made a sibling case that delegates onward
    # (`bash "${repo_root}/tests/<trace>.sh"`) resolve `repo_root` to
    # network-labs, land on this dispatcher through the symlinked entrypoint,
    # and re-enter the case. FS-380-HDS-010-SDS-010-SMS-010 and
    # FS-800-HDS-020-SDS-040-SMS-010 called each other without bound that way.
    # The sibling computes its own root when the variable is absent.
    env -u SMS_TEST_REPO_ROOT \
      PATH="${sibling_path}" \
      NETWORK_LABS_PATH="${workspace_root}/network-labs" \
      NETWORK_LABS_ROOT="${workspace_root}/network-labs" \
      CPM_OVERRIDE_REAL_NIX="${cpm_override_real_nix}" \
      CPM_OVERRIDE_PATH="${lab_cpm}" \
      NETWORK_CPM_PATH="${lab_cpm}" \
      NETWORK_INPUT_PATH_NETWORK_CONTROL_PLANE_MODEL="${lab_cpm}" \
      NETWORK_REPO_DIRECT_TEST_OK=1 \
      SKIP_LIVE_CHECKS="${live_skip}" \
      SMS_TEST_TRACE_ID="${trace_id}" \
      bash "${candidate}"
  )
  run_count=$((run_count + 1))
done

printf 'PASS %s: %d canonical construction implementation(s) completed\n' \
  "${trace_id}" "${run_count}"
