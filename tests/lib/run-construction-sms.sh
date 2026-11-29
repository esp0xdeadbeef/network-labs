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

for candidate in "${candidates[@]}"; do
  printf 'RUN %s: %s\n' "${trace_id}" "${candidate}"
  candidate_repo="$(cd "$(dirname "${candidate}")/.." && pwd)"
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
      NETWORK_LABS_PATH="${workspace_root}/network-labs" \
      NETWORK_LABS_ROOT="${workspace_root}/network-labs" \
      NETWORK_REPO_DIRECT_TEST_OK=1 \
      SKIP_LIVE_CHECKS="${live_skip}" \
      SMS_TEST_TRACE_ID="${trace_id}" \
      bash "${candidate}"
  )
  run_count=$((run_count + 1))
done

printf 'PASS %s: %d canonical construction implementation(s) completed\n' \
  "${trace_id}" "${run_count}"
