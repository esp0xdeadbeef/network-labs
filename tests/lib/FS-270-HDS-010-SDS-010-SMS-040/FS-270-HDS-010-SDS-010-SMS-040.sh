#!/usr/bin/env bash
# GAMP-ID: FS-270-HDS-010-SDS-010-SMS-040
# GAMP-SCOPE: row-local isolated source contract
#
# ROW-LOCAL SOURCE CONTRACT FOR FS-270-HDS-010-SDS-010-SMS-040.
#
# This case owns the lab-side half of the row: the mini-SMT source must still
# resolve this trace as a construction-only row with no runtime targets, and the
# owning CPM entrypoint must exist so the construction half has somewhere to run.
#
# THE OWNING CONSTRUCTION IS NOT RUN HERE.
#
# `tests/lib/run-construction-sms.sh` already runs every sibling repository's
# `tests/<trace>.sh` as a candidate, and the owner of this row
# (network-control-plane-model, per the SMS "Owning Repos") is one of them. This
# case used to invoke that same CPM entrypoint itself, so the row ran the owning
# construction twice; two byte-identical copies of this file made it four times.
# Each CPM invocation builds the HAT lab twice (~6 min per build on a CI runner),
# so the row spent its whole 1800 s per-test budget and died with
# `FAIL FS-270-HDS-010-SDS-010-SMS-040.sh (exit 124)` in run 47730510388.
# Running the same construction once, through the dispatcher that exists for it,
# keeps every assertion and costs one construction instead of four.
set -euo pipefail

repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)}"
trace_id="FS-270-HDS-010-SDS-010-SMS-040"
cpm_root="${NETWORK_CONTROL_PLANE_MODEL_ROOT:-${NETWORK_CPM_REPO:-${repo_root}/../network-control-plane-model}}"
cpm_test="${cpm_root}/tests/FS-270-HDS-010-SDS-010-SMS-040.sh"

echo "--- Source verification ---"
source_output="$("${repo_root}/tests/run-active-lab-mini-smt.sh" --source "${trace_id}")"
printf '%s\n' "${source_output}"

grep -Fxq "traceId=${trace_id}" <<<"${source_output}" || {
  echo "FAIL selector-handoff-source-contract: mini-SMT source did not resolve ${trace_id}" >&2
  exit 1
}
grep -Fxq "kind=construction-only" <<<"${source_output}" || {
  echo "FAIL selector-handoff-source-contract: ${trace_id} must remain construction-only" >&2
  exit 1
}
grep -Fxq "evidenceBoundary=construction-only" <<<"${source_output}" || {
  echo "FAIL selector-handoff-source-contract: ${trace_id} evidence boundary drifted" >&2
  exit 1
}
grep -Fxq "maxRuntimeTargets=0" <<<"${source_output}" || {
  echo "FAIL selector-handoff-source-contract: construction-only row must not declare runtime targets" >&2
  exit 1
}

[[ -x "${cpm_test}" ]] || {
  echo "FAIL selector-handoff-source-contract: missing owning CPM test ${cpm_test}" >&2
  exit 1
}

echo "PASS selector-handoff-source-contract: ${trace_id} stays construction-only and its owning CPM entrypoint is present (run by the dispatcher's candidate pass)"
