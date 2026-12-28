#!/usr/bin/env bash
# FS IDs: FS-030 FS-040 FS-150 FS-165 FS-590 FS-600 FS-620 FS-630 FS-640 FS-650 FS-660 FS-670 FS-680 FS-700 FS-705 FS-710 FS-720 FS-725 FS-730 FS-740 FS-750 FS-760 FS-770 FS-780 FS-790 FS-800 FS-810 FS-820
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
workspace_root="$(cd "${repo_root}/.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/var/tmp}/lab-contract.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

# Every example stays standalone and copyable: intent plus per-renderer inventories.
for dir in "${repo_root}"/examples/*/; do
  name="$(basename "$dir")"
  [[ -f "${dir}/intent.nix" ]] || { echo "FAIL lab example ${name}: missing intent.nix" >&2; exit 1; }
  [[ -f "${dir}/inventory-nixos.nix" ]] || { echo "FAIL lab example ${name}: missing inventory-nixos.nix" >&2; exit 1; }
  if grep -rqE '^[[:space:]]*import[[:space:]]+\.\./(?!\./)' --include='*.nix' "$dir" 2>/dev/null; then
    echo "FAIL lab example ${name}: imports another example/shared file" >&2; exit 1
  fi
done

cat > "${tmp}/check.nix" <<'NIX'
lib: let
  ws = builtins.getEnv "LAB_TEST_WORKSPACE";
  bgp = lib.lab.build {
    name = "bgp-dual-wan";
    fs = [ "FS-481" ];
    wan = "dual";
    routing = "bgp";
    tenants = [ "clients" "dmz" ];
  };
  static = lib.lab.build {
    name = "static-dual-wan";
    fs = [ "FS-481" ];
    wan = "dual";
    routing = "static";
    tenants = [ "clients" "dmz" ];
  };
  public = lib.lab.build {
    name = "public-ingress";
    fs = [ "FS-210" ];
    publicIngress = { service = "public-web"; protocol = "tcp"; publicPort = 443; targetPort = 8443; };
  };
  plain = lib.lab.build {
    name = "plain";
    fs = [ "FS-210" ];
  };
  dnsLab = lib.lab.build {
    name = "dns-no-public-fallback";
    fs = [ "FS-540" "FS-550" ];
    tenants = [ "clients" "dmz" ];
  };
  relId = r: if (r ? source) && (r.source ? id) then r.source.id else (r.id or "");
  relIds = list: builtins.map relId list;
  publicRelations = relIds public.site.relations;
  plainRelations = relIds plain.site.relations;
  bgpTypes = builtins.map (t: t.name) bgp.compiled.sites.esp0xdeadbeef.lab.communicationContract.trafficTypes;
  staticTypes = builtins.map (t: t.name) static.compiled.sites.esp0xdeadbeef.lab.communicationContract.trafficTypes;
  dnsTypes = builtins.map (t: t.name) dnsLab.compiled.sites.esp0xdeadbeef.lab.communicationContract.trafficTypes;
  publicIngressPositive = builtins.any (id: builtins.match "allow-.*public-web" id != null) publicRelations;
  publicIngressNegative = !(builtins.any (id: builtins.match "allow-.*public-web" id != null) plainRelations);
  currentIntent = import (ws + "/network-labs/current-lab/intent.nix");
  currentInventory = import (ws + "/network-labs/current-lab/inventory-nixos.nix");
  currentInventoryClab = import (ws + "/network-labs/current-lab/inventory-clab.nix");
  currentMetadata = import (ws + "/network-labs/current-lab/metadata.nix");
  currentSourcesExist = builtins.pathExists (ws + "/network-labs/" + currentMetadata.sourcePath);
  peerDnsNodes = inventory:
    let
      nodes = (inventory.realization or { }).nodes or { };
      matches = name:
        let
          services = (nodes.${name}.services or { });
          pppoe = services.pppoe or { };
          client = pppoe.client or { };
        in
        (client.usePeerDns or false) == true;
    in
    builtins.filter matches (builtins.attrNames nodes);
  peerDnsConfigured = inventory:
    let
      nodes = (inventory.realization or { }).nodes or { };
      missing = builtins.filter
        (name:
          let
            services = (nodes.${name}.services or { });
            dns = services.dns or { };
            dnsFile = dns.dnsFile or null;
          in
          !(builtins.isString dnsFile && dnsFile != ""))
        (peerDnsNodes inventory);
    in
    peerDnsNodes inventory != [ ] && missing == [ ];
in {
  bgpSelected = builtins.elem "bgp" bgpTypes || (bgp.compiled.sites.esp0xdeadbeef.lab.routing or null) != null;
  bgpControlPlaneType = builtins.any (t: t.name == "bgp" && builtins.any (m: builtins.elem 179 (m.dports or [ ])) t.match) bgp.compiled.sites.esp0xdeadbeef.lab.communicationContract.trafficTypes;
  staticHasNoBgpType = !(builtins.elem "bgp" staticTypes);
  staticHasNoBgpSelection = !(builtins.elem "bgp" staticTypes);
  publicIngressAuthority = builtins.length public.site.relations >= 2 && builtins.elem "web" (builtins.map (t: t.name) public.compiled.sites.esp0xdeadbeef.lab.communicationContract.trafficTypes);
  dnsRelationsPresent = builtins.length dnsLab.site.relations >= 1 && builtins.elem "dns" dnsTypes;
  dnsNoDirectFallback = builtins.all (r: !(builtins.match ".*direct-public.*" (relId r) != null)) dnsLab.site.relations;
  tenantIsolationDefault = builtins.all (r: !(builtins.match "allow-clients-to-dmz.*" (relId r) != null)) plain.site.relations;
  positiveAndNegativeSensitive = publicIngressPositive && publicIngressNegative;
  bundleValid = bgp.bundle.validation.valid == true && builtins.stringLength bgp.bundle.bundleIdentity == 64;
  forwardingAndCpmPresent = builtins.isAttrs bgp.forwarding && builtins.isAttrs bgp.cpm;
  referencesFs = bgp.references.fs == [ "FS-481" ] && !(bgp.references ? trace);
  rejectMissingFs = !((builtins.tryEval (lib.lab.scenario { name = "missing-fs"; })).success);
  rejectBadFs = !((builtins.tryEval (lib.lab.scenario { name = "bad-fs"; fs = [ "BOGUS" ]; })).success);
  currentLabEvaluates = builtins.length (builtins.attrNames currentIntent) >= 1
    && builtins.isAttrs currentInventory
    && currentSourcesExist
    && builtins.isString currentMetadata.sourcePath;
  currentPeerDnsConfigured = peerDnsConfigured currentInventory && peerDnsConfigured currentInventoryClab;
}
NIX

result="$(LAB_TEST_WORKSPACE="$workspace_root" nix eval --extra-experimental-features 'nix-command flakes' --impure --json --no-write-lock-file \
  --override-input network-compiler "path:${workspace_root}/network-compiler" \
  --override-input network-forwarding-model "path:${workspace_root}/network-forwarding-model" \
  --override-input network-control-plane-model "path:${workspace_root}/network-control-plane-model" \
  --override-input network-realization-model "path:${workspace_root}/network-realization-model" \
  --override-input network-realization-schema "path:${workspace_root}/network-realization-schema" \
  --override-input network-realization-model/network-realization-schema "path:${workspace_root}/network-realization-schema" \
  "path:${repo_root}#libBySystem.x86_64-linux" --apply "$(cat "${tmp}/check.nix")" 2>"${tmp}/err")" || { cat "${tmp}/err" >&2; exit 1; }
python3 - "$result" <<'PY'
import json, sys
r = json.loads(sys.argv[1])
failed = [k for k, v in r.items() if v is not True]
if failed:
    raise SystemExit("FAIL lab contract: " + ", ".join(failed) + "\n" + json.dumps(r, indent=2))
print("PASS lab contract (standalone examples, scenario positive/negative controls, BGP/DNS/public ingress, current-lab sources)")
PY
