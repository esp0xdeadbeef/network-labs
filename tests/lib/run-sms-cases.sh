#!/usr/bin/env bash
# GAMP-ID: RTM-GUARD-LABS-FS-270-HDS-010-SDS-010-SMS-020-001
set -euo pipefail

helper_path="$(readlink -f "${BASH_SOURCE[0]}")"
tests_root="$(cd "$(dirname "${helper_path}")/.." && pwd)"
repo_root="$(cd "${tests_root}/.." && pwd)"
trace_id="${1:-$(basename "$0" .sh)}"
[[ "${trace_id}" == FS-*-HDS-*-SDS-*-SMS-* ]] || {
  printf 'usage: %s <trace-id>\n' "$0" >&2
  exit 2
}

mapfile -t cases < <(find "${tests_root}/lib/${trace_id}" -maxdepth 1 \( -type f -o -type l \) -name '*.sh' -print | LC_ALL=C sort)
((${#cases[@]} > 0)) || {
  printf 'FAIL %s: no internal test cases found\n' "${trace_id}" >&2
  exit 1
}
# A CASE THAT DECLARES ITSELF A LIVE PROBE DOES NOT RUN IN CONSTRUCTION.
#
# `run-construction-sms.sh` already has this switch (`SKIP_LIVE_CHECKS`, opt-in
# through `NETWORK_LABS_RUN_SMT_LIVE_CHECKS`) and this dispatcher did not, so the
# HAT probes under a trace's case directory ran as part of the construction row.
# Measured: `tests/FS-260-HDS-010-SDS-010-SMS-015.sh` failed the whole labs sweep
# with
#
#   FAIL: SSH to s-router-clab failed (FC1)
#
# because the three cases in `tests/lib/FS-260-HDS-010-SDS-010-SMS-015/` are all
# `# GAMP-SCOPE: HAT probe — live CLAB runtime nft ruleset verification`, and no
# runner has s-router-clab. The verdict that matters here is that the probes are
# declared live and reachable through their HAT lane, not that a construction
# sweep can ssh somewhere.
live_skip="0"
if [[ "${NETWORK_LABS_RUN_SMT_LIVE_CHECKS:-0}" != "1" ]]; then
  live_skip="1"
fi

for test_case in "${cases[@]}"; do
  if [[ "${live_skip}" == "1" ]] \
    && grep -qiE '^#[[:space:]]*GAMP-SCOPE:.*\blive\b' "${test_case}" 2>/dev/null; then
    printf 'NOT-RUN (live probe, set NETWORK_LABS_RUN_SMT_LIVE_CHECKS=1): %s\n' "$(basename "${test_case}")"
    continue
  fi
  # SMS_TEST_REPO_ROOT tells a case which repository owns it. These cases are
  # row-local to this repository, so it is correct here, but any case that
  # delegates onward (`bash "${repo_root}/tests/<trace>.sh"`) inherits the
  # value. When the delegated entrypoint lives in a sibling repository that
  # symlinks its entrypoints back to a shared dispatcher, the inherited value
  # points the delegation at this repository's dispatcher instead, which
  # re-enters the same case: FS-380-HDS-010-SDS-010-SMS-010 and
  # FS-800-HDS-020-SDS-040-SMS-010 called each other without bound. Do not
  # leak the root into cases that run other repositories' entrypoints; each
  # dispatcher sets it for the cases it owns.
  SKIP_LIVE_CHECKS="${live_skip}" \
    SMS_TEST_REPO_ROOT="${repo_root}" SMS_TEST_TRACE_ID="${trace_id}" bash "${test_case}"
done
