#!/usr/bin/env bash
# GAMP-ID: FS-981-HDS-010-SDS-010-SMS-030
# GAMP-FS: FS-981
# GAMP-TRACE: FS-981-HDS-010-SDS-010-SMS-030
# GAMP-SCOPE: construction-review
#
# FS-981: an SMS-controlled construction entrypoint is exactly
# `tests/<full-trace-chain-id>.sh`. A trace-bound behavior test that is not the
# selected entrypoint may carry an internal descriptive suffix; the suffix does
# not turn that file into a second entrypoint for the row.
set -euo pipefail

repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)}"
tmpdir="$(mktemp -d)"
trap 'rm -rf "${tmpdir}"' EXIT

fail() {
  printf 'FAIL FS-981-HDS-010-SDS-010-SMS-030: %s\n' "$*" >&2
  exit 1
}

noncanonical_diagnostic() {
  local trace_id="$1" observed="$2"
  printf 'diagnostic.sms-test-entrypoint-noncanonical: trace=%s observed=%s required=tests/%s.sh\n' \
    "${trace_id}" "${observed}" "${trace_id}" >&2
}

resolve_construction_entrypoint() {
  local tests_dir="$1" trace_id="$2"
  local exact="${tests_dir}/${trace_id}.sh"
  local -a candidates=()

  if [[ -e "${exact}" || -L "${exact}" ]]; then
    printf '%s\n' "${exact}"
    return 0
  fi

  mapfile -t candidates < <(
    find "${tests_dir}" -maxdepth 1 \( -type f -o -type l \) \
      -name "${trace_id}-*.sh" -printf '%f\n' 2>/dev/null | LC_ALL=C sort
  )
  if ((${#candidates[@]} > 0)); then
    noncanonical_diagnostic "${trace_id}" "tests/${candidates[0]}"
    return 1
  fi
  return 2
}

selected_count=0
behavior_count=0
while IFS= read -r name; do
  [[ -n "${name}" ]] || continue
  path="${repo_root}/tests/${name}"
  base="${name%.sh}"

  case "${base}" in
    smt-live-*|live-*-*)
      fail "noncanonical SMS entrypoint: ${name}"
      ;;
  esac

  if [[ "${base}" =~ ^FS-[0-9]+-HDS-[0-9]+-SDS-[0-9]+-SMS-[0-9]+$ ]]; then
    selected_count=$((selected_count + 1))
    [[ -x "${path}" ]] || fail "selected construction entrypoint is not executable: ${name}"
  elif [[ "${base}" =~ ^FS-[0-9]+-HDS-[0-9]+-SDS-[0-9]+-SMS-[0-9]+-.+$ ]]; then
    behavior_count=$((behavior_count + 1))
    declared="$(sed -n 's/^# GAMP-ID:[[:space:]]*//p' "${path}" | head -n1)"
    [[ -n "${declared}" ]] \
      || fail "trace-bound behavior test declares no GAMP-ID: ${name}"
    [[ "${base}" == "${declared}" || "${base}" == "${declared}"-* ]] \
      || fail "trace-bound behavior test ${name} declares GAMP-ID ${declared}"
  fi
done < <(
  find "${repo_root}/tests" -maxdepth 1 \( -type f -o -type l \) -name 'FS-*.sh' \
    -printf '%f\n' 2>/dev/null | LC_ALL=C sort
)

((selected_count > 0)) \
  || fail "no canonical construction entrypoint found"

trace_id="FS-981-HDS-010-SDS-010-SMS-030"

mkdir -p "${tmpdir}/noncanonical"
printf '#!/usr/bin/env bash\nexit 0\n' >"${tmpdir}/noncanonical/${trace_id}-controlled-scenario.sh"
chmod +x "${tmpdir}/noncanonical/${trace_id}-controlled-scenario.sh"
if resolve_construction_entrypoint "${tmpdir}/noncanonical" "${trace_id}" \
  >"${tmpdir}/noncanonical.out" 2>"${tmpdir}/noncanonical.err"; then
  fail "noncanonical selected entrypoint was accepted"
fi
grep -F "diagnostic.sms-test-entrypoint-noncanonical: trace=${trace_id}" \
  "${tmpdir}/noncanonical.err" >/dev/null \
  || fail "noncanonical selected entrypoint did not emit its diagnostic"
grep -F "required=tests/${trace_id}.sh" "${tmpdir}/noncanonical.err" >/dev/null \
  || fail "noncanonical diagnostic did not name the canonical recovery path"

mkdir -p "${tmpdir}/canonical"
printf '#!/usr/bin/env bash\nexit 0\n' >"${tmpdir}/canonical/${trace_id}.sh"
chmod +x "${tmpdir}/canonical/${trace_id}.sh"
resolved="$(resolve_construction_entrypoint "${tmpdir}/canonical" "${trace_id}")" \
  || fail "canonical selected entrypoint did not resolve"
[[ "${resolved}" == "${tmpdir}/canonical/${trace_id}.sh" ]] \
  || fail "canonical selected entrypoint resolved to ${resolved}"

mkdir -p "${tmpdir}/behavior"
printf '#!/usr/bin/env bash\n# GAMP-ID: %s\nexit 0\n' "${trace_id}" \
  >"${tmpdir}/behavior/${trace_id}-behavior.sh"
chmod +x "${tmpdir}/behavior/${trace_id}-behavior.sh"
if resolve_construction_entrypoint "${tmpdir}/behavior" "${trace_id}" \
  >"${tmpdir}/behavior.out" 2>"${tmpdir}/behavior.err"; then
  fail "behavior test was selected as the SMS construction entrypoint"
fi
grep -F "diagnostic.sms-test-entrypoint-noncanonical: trace=${trace_id}" \
  "${tmpdir}/behavior.err" >/dev/null \
  || fail "behavior-only directory did not emit the noncanonical diagnostic"

printf 'PASS FS-981-HDS-010-SDS-010-SMS-030: %s selected entrypoint(s), %s trace-bound behavior test(s)\n' \
  "${selected_count}" "${behavior_count}"
