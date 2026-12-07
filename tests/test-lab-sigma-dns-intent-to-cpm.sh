#!/usr/bin/env bash
# GAMP-ID: RTM-GUARD-LABS-LAB-SIGMA-DNS-INTENT-TO-CPM-001
# GAMP-SCOPE: software-module-test (construction-only)
#
# The CPM compile invocation belongs to network-control-plane-model. This case
# owns the lab-side half: the canonical intent must carry the DNS service and
# the service-origin exit relation ahead of the tenant DNS deny for both
# modeled renderer sites. It is not a live DNS probe.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
lab_dir="${repo_root}/GAMP/SAT"

predicate() {
  local intent_file="$1"
  nix-instantiate --eval --strict --json --expr "
let
  intent = import ${intent_file};
  rel = site: id:
    let hits = builtins.filter (r: (r.id or null) == id) site.communicationContract.relations;
    in if hits == [] then null else builtins.head hits;
  services = site: map (s: s.name or \"\") (site.communicationContract.services or []);
  allowShape = r: scope:
    r != null
    && (r.action or null) == \"allow\"
    && (r.trafficType or null) == \"dns\"
    && (r.from.kind or null) == \"service\"
    && (r.to.kind or null) == \"external\"
    && (r.to.scope or null) == scope;
  nixosAllow = rel intent.esp.nixos \"allow-site-dns-service-to-uplinks\";
  clabAllow = rel intent.esp.clab \"allow-clab-site-dns-service-to-wan\";
  nixosDeny = rel intent.esp.nixos \"deny-tenant-dns-to-uplinks\";
  clabDeny = rel intent.esp.clab \"deny-normal-tenant-dns-to-wan\";
in {
  nixosHasDnsService = builtins.elem \"site-dns-mgmt\" (services intent.esp.nixos);
  clabHasDnsService = builtins.elem \"clab-site-dns\" (services intent.esp.clab);
  nixosAllowShape = allowShape nixosAllow \"nixos-router-core-isp-a\";
  clabAllowShape = allowShape clabAllow \"clab-router-core-simulated-isp\";
  nixosPriority = nixosAllow.priority or 999;
  clabPriority = clabAllow.priority or 999;
  nixosDenyPriority = nixosDeny.priority or 999;
  clabDenyPriority = clabDeny.priority or 999;
}
" | jq -e '
  .nixosHasDnsService == true
  and .clabHasDnsService == true
  and .nixosAllowShape == true
  and .clabAllowShape == true
  and .nixosPriority < .nixosDenyPriority
  and .clabPriority < .clabDenyPriority
' >/dev/null
}

if ! predicate "${lab_dir}/intent.nix"; then
  echo "FAIL lab-sigma-dns-intent-to-cpm: modeled DNS service exit is missing or shadowed by tenant DNS deny" >&2
  exit 1
fi

# Seeded negative: remove the modeled service-origin relation from a scratch
# copy and prove the predicate rejects it.
scratch="$(mktemp -d)"
trap 'rm -rf "${scratch}"' EXIT
cp -a "${lab_dir}/." "${scratch}/"
python3 - "${scratch}/intent.nix" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
needle = 'id = "allow-site-dns-service-to-uplinks";'
pos = text.find(needle)
if pos < 0:
    raise SystemExit("could not locate allow-site-dns-service-to-uplinks relation for seeded mutation")
span = None
for start in [i for i, ch in enumerate(text[:pos]) if ch == "{"]:
    depth = 0
    for i in range(start, len(text)):
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                body = text[start : i + 1]
                if needle in body and 'action = "allow";' in body:
                    span = (start, i + 1)
                break
if span is None:
    raise SystemExit("could not locate relation block for seeded mutation")
start, end = span
while end < len(text) and text[end] in ", \n\t":
    end += 1
path.write_text(text[:start] + text[end:])
PY

if predicate "${scratch}/intent.nix"; then
  echo "FAIL lab-sigma-dns-intent-to-cpm: seeded removal of the DNS service exit was accepted" >&2
  exit 1
fi

echo "PASS lab-sigma-dns-intent-to-cpm"
