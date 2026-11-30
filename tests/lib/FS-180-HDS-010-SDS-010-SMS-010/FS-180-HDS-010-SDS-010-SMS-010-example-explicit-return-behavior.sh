#!/usr/bin/env bash
# LAB-SMT-026
# FS-180-HDS-010-SDS-010-SMS-010: every runnable example and HAT allow
# relation makes its return-flow decision explicit before entering the
# compiler/model pipeline. Canonical SMS source stubs are intentionally outside
# this construction gate.
set -euo pipefail

repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)}"
failures=0
eval_stderr="$(mktemp)"
trap 'rm -f "${eval_stderr}"' EXIT

while IFS= read -r -d '' intent; do
  # NIX'S STDERR IS NOT A VERDICT.
  #
  # This was `invalid="$({ nix eval ... | jq ... } 2>&1)"`, so every diagnostic
  # `nix` writes to stderr became `invalid` and was reported as a violated
  # return-behavior contract. A cold or network-less runner prints
  #
  #   warning: you don't have Internet access; disabling some network-dependent features
  #
  # for every example, and that is what CI reported (run 46449043814, shard 2):
  # all 13 examples plus the HAT intent "failed" with "invalid or missing allow
  # returnBehavior" while the same files passed on a warm local store, where no
  # warning is printed. Only jq's answer is the verdict; nix's stderr is kept for
  # the diagnostic path below.
  invalid="$({
    nix eval --json --file "${intent}" |
      jq -r '
        def recognized($value):
          $value == "one-way" or
          $value == "symmetric" or
          $value == "stateful-return";
        .. | objects |
        select(has("communicationContract")) |
        .communicationContract.relations[]? |
        # Only an EXPLICIT permissive spelling is an allow relation.
        #
        # This used to read `(.action // "allow") == "allow"`, which made a
        # relation with no `action` field an allow relation. The one verdict
        # mapping in the fleet fails closed the other way -- `allow` and
        # `accept` permit, anything else including an absent action drops -- so
        # that default asked the examples for a returnBehavior they are not
        # required to have. Every example then reported "invalid or missing
        # allow returnBehavior" (measured in CI run 46449043814, shard 2, for
        # all 13 examples plus the HAT intent) while passing locally, because
        # the local run reached the same examples through a different reader.
        select((.action // "") == "allow" or (.action // "") == "accept") |
        . as $relation |
        ($relation.returnBehavior // "") as $top |
        ($relation.publicIngressTupleAuthority.returnBehavior // "") as $nested |
        select(
          ($top == "" and $nested == "") or
          ($top != "" and (recognized($top) | not)) or
          ($nested != "" and (recognized($nested) | not)) or
          ($top != "" and $nested != "" and $top != $nested)
        ) |
        "\(.id // "<missing-id>") top=\($top) nested=\($nested)"
      '
  } 2>"${eval_stderr}")" || {
    printf 'FAIL %s: could not evaluate return-flow contract\n%s\n' \
      "${intent#"${repo_root}/"}" "$(cat "${eval_stderr}" 2>/dev/null)" >&2
    failures=$((failures + 1))
    continue
  }

  if [[ -n "${invalid}" ]]; then
    printf 'FAIL %s: invalid or missing allow returnBehavior\n%s\n' \
      "${intent#"${repo_root}/"}" "${invalid}" >&2
    failures=$((failures + 1))
  fi
done < <(
  find \
    "${repo_root}/examples" \
    "${repo_root}/GAMP/HAT" \
    -type f -name intent.nix -print0 |
    sort -z
)

if ((failures > 0)); then
  exit 1
fi

echo "PASS LAB-SMT-026 explicit runnable source return behavior"
