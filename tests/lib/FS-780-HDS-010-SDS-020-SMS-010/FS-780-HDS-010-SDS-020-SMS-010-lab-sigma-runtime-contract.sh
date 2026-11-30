#!/usr/bin/env bash
# GAMP-ID: RTM-GUARD-LABS-FS-780-HDS-010-SDS-020-SMS-010-LAB-SIGMA-RUNTIME-CONTRACT-001
set -euo pipefail

repo_root="${SMS_TEST_REPO_ROOT:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel 2>/dev/null || cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
lab_dir="${repo_root}/GAMP/SAT"

status=0
missing_paths=()

missing() {
  local path="$1"
  missing_paths+=("${path}")
  status=1
}

report_missing() {
  cat >&2 <<EOF
FATAL network-labs lab-s-sigma runtime contract is not implemented yet.

missing:
EOF
  printf '  - %s\n' "${missing_paths[@]}" >&2
  cat >&2 <<'EOF'

This red failure may be removed only after network-labs owns the controlled SAT
source under GAMP/SAT/ and exposes explicit staging entrypoints for:

  - getIntent or getCompilerInput: plain semantic compiler input
  - getInventory: plain non-secret realization facts
  - getInventorySops: encrypted/test-injected realization facts
  - getResolvedInventory: getInventory merged with getInventorySops

The lab guard must also fail hard before compile/rebuild when plain lab files
contain real public IPv4/GUA IPv6 values, deployment MACs classified secret,
overlay client addresses classified secret, or raw route/firewall/bridge glue.
EOF
}

[[ -d "${lab_dir}" ]] || missing "${lab_dir}/"
[[ -f "${lab_dir}/flake.nix" ]] || missing "${lab_dir}/flake.nix"
[[ -f "${lab_dir}/getIntent.nix" || -f "${lab_dir}/getCompilerInput.nix" ]] || missing "${lab_dir}/getIntent.nix or getCompilerInput.nix"
[[ -f "${lab_dir}/getInventory.nix" ]] || missing "${lab_dir}/getInventory.nix"
[[ -f "${lab_dir}/getInventorySops.nix" ]] || missing "${lab_dir}/getInventorySops.nix"
[[ -f "${lab_dir}/getResolvedInventory.nix" ]] || missing "${lab_dir}/getResolvedInventory.nix"

if [[ "${status}" -ne 0 ]]; then
  report_missing
  exit "${status}"
fi

for renderer in nixos clab; do
  nix eval --extra-experimental-features 'nix-command flakes' --impure --expr "
  let
    resolved = import ${lab_dir}/getResolvedInventory.nix { renderer = \"${renderer}\"; };
    values = builtins.toJSON (resolved.controlPlane or { });
    has = needle: builtins.match \".*\${needle}.*\" values != null;
    nodes = resolved.realization.nodes or { };
    dnsForwarderNodes =
      builtins.filter
        (nodeName:
          builtins.hasAttr \"forwarders\" (((nodes.\${nodeName} or { }).services or { }).dns or { }))
        (builtins.attrNames nodes);
    hostilePrefix =
      resolved.controlPlane.sites.esp.clab.tenants.hostile.routedPrefixes.hostile-public or null;
  in
    if has \"runtime-public-dns-\" then
      throw \"lab-sigma getResolvedInventory(${renderer}) still contains runtime-public-dns-* placeholders; resolve them through getInventorySops before compiler/rendering\"
    else if dnsForwarderNodes != [ ] then
      throw \"lab-sigma getResolvedInventory(${renderer}) must not define services.dns.forwarders in inventory; DNS resolver policy belongs in intent/NFM, inventory may only choose service realization technology\"
    else if hostilePrefix == null || hostilePrefix.sourceFile != \"/run/secrets/access-node-ipv6-prefix-esp-clab-router-access-hostile\" then
      throw \"lab-sigma getResolvedInventory(${renderer}) must realize the hostile runtime IPv6 routed prefix from getInventorySops\"
    else
      true
" >/dev/null
done

nix eval --extra-experimental-features 'nix-command flakes' --impure --expr "
  let
    inventory = import ${lab_dir}/inventory.nix;
    nodes = inventory.realization.nodes;
    site = import ${lab_dir}/intent.nix;
    nixosRelations = site.esp.nixos.communicationContract.relations;
    clabRelations = site.esp.clab.communicationContract.relations;
    hasRelation =
      builtins.any
        (relation:
          (relation.id or null) == \"allow-site-dns-service-to-uplinks\"
          && (relation.from.kind or null) == \"service\"
          && (relation.from.name or null) == \"site-dns-mgmt\")
        nixosRelations;
    hasClabDnsWanRelation =
      builtins.any
        (relation:
          (relation.id or null) == \"allow-clab-site-dns-service-to-wan\"
          && (relation.from.kind or null) == \"service\"
          && (relation.from.name or null) == \"clab-site-dns\"
          && (relation.to.kind or null) == \"external\"
          # FS-322: an exit is selected by the scope that owns it, not by a
          # relation-level exit name; the clab WAN exit is the simulated ISP core.
          && (relation.to.scope or null) == \"clab-router-core-simulated-isp\"
          && (relation.trafficType or null) == \"dns\"
          && (relation.priority or 999) < 25)
        clabRelations;
    dnsForwarderNodes =
      builtins.filter
        (nodeName:
          builtins.hasAttr \"forwarders\" (((nodes.\${nodeName} or { }).services or { }).dns or { }))
        (builtins.attrNames nodes);
    policyPorts = nodes.esp-nixos-router-policy.ports;
    upstreamPorts = nodes.esp-nixos-router-upstream.ports;
    hostBridges = inventory.deployment.hosts.s-router-test.bridgeNetworks;
    # FS-322: the management access scope models its exit explicitly (selects
    # isp-a), so the DNS management service lane is realized for that modeled
    # exit.  Requiring a second ISP lane would assert a redundancy the access
    # scope does not declare.
    hasMgmtWanPorts =
      (policyPorts.upstream-mgmt-isp-a.link or null) == \"p2p-nixos-router-policy-nixos-router-upstream--access-nixos-router-access-mgmt--uplink-isp-a\"
      && (upstreamPorts.policy-mgmt-isp-a.link or null) == \"p2p-nixos-router-policy-nixos-router-upstream--access-nixos-router-access-mgmt--uplink-isp-a\";
    hasMgmtWanBridges =
      builtins.hasAttr \"br-nixos-policy-upstream-access-mgmt-isp-a\" hostBridges;
    clabPolicyPorts = nodes.esp-clab-router-policy.ports;
    clabUpstreamPorts = nodes.esp-clab-router-upstream.ports;
    clabHostBridges = inventory.deployment.hosts.s-router-clab.bridgeNetworks;
    hasClabMgmtWanPorts =
      (clabPolicyPorts.upstream-mgmt.link or null) == \"p2p-clab-router-policy-clab-router-upstream--access-clab-router-access-mgmt--uplink-wan\"
      && (clabUpstreamPorts.policy-mgmt.link or null) == \"p2p-clab-router-policy-clab-router-upstream--access-clab-router-access-mgmt--uplink-wan\";
    hasClabMgmtWanBridge = builtins.hasAttr \"br-clab-policy-upstream-access-mgmt\" clabHostBridges;
    runtimeSites = inventory.controlPlane.sites.esp;
    routedCoreRuntimeInterfaces = [
      runtimeSites.nixos.overlays.east-west.runtimeNodes.nixos-router-core-nebula.service.interface
      runtimeSites.hetz.overlays.east-west.runtimeNodes.hetz-router-nebula-core.service.interface
      runtimeSites.clab.overlays.east-west.runtimeNodes.clab-router-core-nebula.service.interface
    ];
    routedCoreRuntimeInterfacesMatchOverlayFirewall =
      builtins.all (name: name == \"overlay-west\") routedCoreRuntimeInterfaces;
  in
    if !hasRelation then
      throw \"s-router-test nixos intent must allow the modeled site-dns-mgmt service to reach WAN DNS forwarders before tenant DNS-to-uplink denies\"
    else if !hasClabDnsWanRelation then
      throw \"s-router-test clab intent must allow the modeled clab-site-dns service to reach WAN DNS forwarders before tenant DNS-to-wan denies\"
    else if dnsForwarderNodes != [ ] then
      throw \"s-router-test inventory must not define services.dns.forwarders; DNS lookup path and resolver policy belong in intent/NFM, inventory may only realize service technology and physical/runtime facts\"
    else if !hasMgmtWanPorts then
      throw \"s-router-test nixos inventory must explicitly realize the site-dns-mgmt policy/upstream WAN lane for the scope-selected exit isp-a\"
    else if !hasMgmtWanBridges then
      throw \"s-router-test nixos deployment host must declare bridge networks for site-dns-mgmt policy/upstream WAN lanes\"
    else if !hasClabMgmtWanPorts then
      throw \"s-router-test clab inventory must explicitly realize clab-site-dns policy/upstream WAN lane\"
    else if !hasClabMgmtWanBridge then
      throw \"s-router-test clab deployment host must declare the clab-site-dns policy/upstream WAN bridge\"
    else if !routedCoreRuntimeInterfacesMatchOverlayFirewall then
      throw \"s-router-test routed core Nebula runtime service interfaces must use overlay-west, matching the rendered overlay firewall interface instead of defaulting to nebula1\"
    else
      true
" >/dev/null

echo "PASS lab-sigma-runtime-contract"
